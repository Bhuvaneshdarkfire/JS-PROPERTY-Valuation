import { createContext, useCallback, useContext, useEffect, useState, type ReactNode } from 'react'
import { useQueryClient } from '@tanstack/react-query'
import { api, refreshSession, tokens } from './api'
import type { Me } from './types'

interface AuthState {
  user: Me | null
  ready: boolean
  login(email: string, password: string): Promise<void>
  logout(): Promise<void>
  reload(): Promise<void>
}

const Ctx = createContext<AuthState | null>(null)

export function AuthProvider({ children }: { children: ReactNode }) {
  const qc = useQueryClient()
  const [user, setUser] = useState<Me | null>(null)
  const [ready, setReady] = useState(false)

  const reset = useCallback(() => {
    tokens.clear()
    setUser(null)
    qc.clear()
  }, [qc])

  useEffect(() => {
    tokens.onSessionExpired(reset)
    ;(async () => {
      try {
        if (await refreshSession()) setUser(await api.get<Me>('/auth/me'))
      } catch {
        tokens.clear()
      } finally {
        setReady(true)
      }
    })()
  }, [reset])

  const login = async (email: string, password: string) => {
    const r = await api.post<{ accessToken: string; refreshToken: string; user: Me }>('/auth/login', { email, password })
    if (r.user.role !== 'ADMIN') {
      // Engineers use the mobile app; do not keep their session in the admin portal.
      await api.post('/auth/logout', { refreshToken: r.refreshToken }).catch(() => undefined)
      throw new Error('This portal is for administrators. Engineers should use the JS Property Valuation Platform mobile app.')
    }
    tokens.set(r.accessToken, r.refreshToken)
    setUser(await api.get<Me>('/auth/me'))
  }

  const logout = async () => {
    const rt = tokens.refresh
    if (rt) await api.post('/auth/logout', { refreshToken: rt }).catch(() => undefined)
    reset()
  }

  const reload = async () => setUser(await api.get<Me>('/auth/me'))

  return <Ctx.Provider value={{ user, ready, login, logout, reload }}>{children}</Ctx.Provider>
}

// eslint-disable-next-line react-refresh/only-export-components
export function useAuth() {
  const v = useContext(Ctx)
  if (!v) throw new Error('useAuth outside AuthProvider')
  return v
}
