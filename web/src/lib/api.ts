import axios, { AxiosError, type AxiosRequestConfig } from 'axios'

/**
 * API client. The access token lives only in memory; the refresh token is kept in
 * sessionStorage (cleared when the tab closes) so a page reload keeps the session.
 * No secrets are compiled into the bundle: the API base URL is the only config.
 */
export const API_BASE = (import.meta.env.VITE_API_BASE_URL as string | undefined) ?? '/api/v1'
const REFRESH_KEY = 'dpb.rt'

let accessToken: string | null = null
let refreshing: Promise<string | null> | null = null
let onExpired: (() => void) | null = null

export const tokens = {
  set(access: string, refresh: string) {
    accessToken = access
    sessionStorage.setItem(REFRESH_KEY, refresh)
  },
  clear() {
    accessToken = null
    sessionStorage.removeItem(REFRESH_KEY)
  },
  get refresh() {
    return sessionStorage.getItem(REFRESH_KEY)
  },
  get access() {
    return accessToken
  },
  onSessionExpired(cb: () => void) {
    onExpired = cb
  },
}

export const http = axios.create({ baseURL: API_BASE, timeout: 60_000 })

http.interceptors.request.use((cfg) => {
  if (accessToken) cfg.headers.set('Authorization', `Bearer ${accessToken}`)
  return cfg
})

/** Single-flight refresh with rotation: concurrent 401s share one refresh call. */
export async function refreshSession(): Promise<string | null> {
  const rt = tokens.refresh
  if (!rt) return null
  refreshing ??= axios
    .post(`${API_BASE}/auth/refresh`, { refreshToken: rt })
    .then((r) => {
      tokens.set(r.data.accessToken, r.data.refreshToken)
      return r.data.accessToken as string
    })
    .catch(() => {
      tokens.clear()
      return null
    })
    .finally(() => {
      refreshing = null
    })
  return refreshing
}

http.interceptors.response.use(undefined, async (error: AxiosError) => {
  const cfg = error.config as (AxiosRequestConfig & { _retried?: boolean }) | undefined
  const url = cfg?.url ?? ''
  if (error.response?.status === 401 && cfg && !cfg._retried && !url.startsWith('/auth/')) {
    cfg._retried = true
    const t = await refreshSession()
    if (t) return http(cfg)
    onExpired?.()
  }
  throw error
})

export interface ApiErrorBody { statusCode: number; code: string; message: string; details?: unknown }

/** Human-readable message from any API/network error. */
export function errorMessage(e: unknown): string {
  if (axios.isAxiosError(e)) {
    const b = e.response?.data as Partial<ApiErrorBody> | undefined
    if (b?.code === 'VALIDATION_ERROR' && Array.isArray(b.details) && b.details.length) return (b.details as string[]).join('; ')
    if (b?.code === 'INCOMPLETE_CASE' && Array.isArray(b.details)) return `${b.message}: ${(b.details as string[]).join('; ')}`
    if (b?.message) return Array.isArray(b.message) ? b.message.join('; ') : b.message
    if (e.code === 'ECONNABORTED') return 'The server took too long to respond.'
    if (!e.response) return 'Cannot reach the server. Check your connection.'
    return `Request failed (${e.response.status})`
  }
  return e instanceof Error ? e.message : String(e)
}
export const errorCode = (e: unknown) => (axios.isAxiosError(e) ? (e.response?.data as Partial<ApiErrorBody> | undefined)?.code : undefined)

export const api = {
  get: <T>(url: string, params?: object) => http.get<T>(url, { params, paramsSerializer: { indexes: null } }).then((r) => r.data),
  post: <T>(url: string, body?: unknown) => http.post<T>(url, body).then((r) => r.data),
  put: <T>(url: string, body?: unknown) => http.put<T>(url, body).then((r) => r.data),
  patch: <T>(url: string, body?: unknown) => http.patch<T>(url, body).then((r) => r.data),
  delete: <T>(url: string) => http.delete<T>(url).then((r) => r.data),
  blob: (url: string) => http.get<Blob>(url, { responseType: 'blob' }).then((r) => r.data),
  upload: <T>(url: string, form: FormData) => http.post<T>(url, form).then((r) => r.data),
}
