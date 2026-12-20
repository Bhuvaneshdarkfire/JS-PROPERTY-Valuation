import { useQuery } from '@tanstack/react-query'
import { useEffect, useMemo } from 'react'
import { api } from '../lib/api'

/** Files are private: fetch with the bearer token and show via an object URL. */
export function useAuthBlob(url: string | null) {
  const q = useQuery({ queryKey: ['blob', url], queryFn: () => api.blob(url!), enabled: !!url, staleTime: 5 * 60_000 })
  const objectUrl = useMemo(() => (q.data ? URL.createObjectURL(q.data) : null), [q.data])
  useEffect(() => () => { if (objectUrl) URL.revokeObjectURL(objectUrl) }, [objectUrl])
  return { ...q, objectUrl }
}

export function AuthImage({ url, alt, className }: { url: string; alt: string; className?: string }) {
  const { objectUrl, isError } = useAuthBlob(url)
  if (isError) return <div className={`flex items-center justify-center bg-slate-100 text-xs text-muted ${className ?? ''}`}>Unavailable</div>
  if (!objectUrl) return <div className={`animate-pulse bg-slate-100 ${className ?? ''}`} />
  return <img src={objectUrl} alt={alt} className={className} />
}

/** Opens or downloads a private file. */
export async function openFile(url: string, fileName: string, download = false) {
  const blob = await api.blob(url)
  const href = URL.createObjectURL(blob)
  if (download) {
    const a = document.createElement('a')
    a.href = href
    a.download = fileName
    a.click()
  } else {
    window.open(href, '_blank', 'noopener')
  }
  setTimeout(() => URL.revokeObjectURL(href), 60_000)
}
