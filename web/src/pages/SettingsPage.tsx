import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useEffect, useState, type FormEvent } from 'react'
import { api, errorMessage } from '../lib/api'
import { useAuth } from '../lib/auth'
import { PASSWORD_HINT, PASSWORD_RULE } from '../lib/format'
import { AuthImage } from '../components/AuthImage'
import { Button, Card, ErrorBox, Input, Loading, Textarea, toast } from '../components/ui'
import { PageHeader } from '../components/Layout'

interface Org { name: string; code: string; address?: string | null; phone?: string | null; email?: string | null; website?: string | null; settings: { reportDisclaimer?: string }; hasLogo: boolean; updatedAt: string }

export function SettingsPage() {
  return (
    <>
      <PageHeader title="Settings" />
      <div className="grid gap-6 lg:grid-cols-2">
        <OrganizationCard />
        <div className="flex flex-col gap-6">
          <ProfileCard />
          <PasswordCard />
        </div>
      </div>
    </>
  )
}

function OrganizationCard() {
  const qc = useQueryClient()
  const q = useQuery({ queryKey: ['organization'], queryFn: () => api.get<Org>('/organization') })
  const [f, setF] = useState({ name: '', address: '', phone: '', email: '', website: '', reportDisclaimer: '' })
  useEffect(() => {
    if (q.data) setF({ name: q.data.name, address: q.data.address ?? '', phone: q.data.phone ?? '', email: q.data.email ?? '', website: q.data.website ?? '', reportDisclaimer: q.data.settings?.reportDisclaimer ?? '' })
  }, [q.data])
  const save = useMutation({
    mutationFn: () => api.patch<Org>('/organization', {
      name: f.name.trim(), address: f.address.trim(), email: f.email.trim() || undefined, website: f.website.trim() || undefined, phone: f.phone.trim() || undefined,
      settings: { reportDisclaimer: f.reportDisclaimer.trim() },
    }),
    onSuccess: (o) => { qc.setQueryData(['organization'], o); toast('Organization details saved') },
  })
  const logo = useMutation({
    mutationFn: (file: File) => { const fd = new FormData(); fd.append('file', file); return api.upload<Org>('/organization/logo', fd) },
    onSuccess: (o) => { qc.setQueryData(['organization'], o); qc.invalidateQueries({ queryKey: ['blob', '/organization/logo'] }); toast('Logo updated') },
    onError: (e) => toast(errorMessage(e), true),
  })
  if (q.isPending) return <Card title="Organization & report branding"><Loading /></Card>
  if (q.isError) return <ErrorBox error={errorMessage(q.error)} />
  return (
    <Card title="Organization & report branding">
      <form className="flex flex-col gap-4" onSubmit={(e) => { e.preventDefault(); save.mutate() }}>
        {save.isError && <ErrorBox error={errorMessage(save.error)} />}
        <div className="flex items-center gap-4">
          {q.data.hasLogo ? <AuthImage key={q.data.updatedAt} url="/organization/logo" alt="Organization logo" className="h-16 w-16 rounded border border-line object-contain" /> : <div className="flex h-16 w-16 items-center justify-center rounded border border-dashed border-line text-xs text-muted">No logo</div>}
          <label className="cursor-pointer text-sm font-semibold text-teal hover:underline">
            {logo.isPending ? 'Uploading…' : 'Upload logo (PNG/JPEG, ≤ 2 MB)'}
            <input type="file" accept="image/png,image/jpeg" className="sr-only" onChange={(e) => { const file = e.target.files?.[0]; if (file) logo.mutate(file); e.target.value = '' }} />
          </label>
        </div>
        <Input label="Organization name" required value={f.name} onChange={(e) => setF({ ...f, name: e.target.value })} />
        <Textarea label="Address" value={f.address} onChange={(e) => setF({ ...f, address: e.target.value })} />
        <div className="grid gap-4 sm:grid-cols-2">
          <Input label="Phone" value={f.phone} onChange={(e) => setF({ ...f, phone: e.target.value })} />
          <Input label="Email" type="email" value={f.email} onChange={(e) => setF({ ...f, email: e.target.value })} />
        </div>
        <Input label="Website" type="url" placeholder="https://" value={f.website} onChange={(e) => setF({ ...f, website: e.target.value })} />
        <Textarea label="Report disclaimer" hint="Printed at the end of every valuation report." maxLength={3000} value={f.reportDisclaimer} onChange={(e) => setF({ ...f, reportDisclaimer: e.target.value })} />
        <div><Button type="submit" loading={save.isPending}>Save</Button></div>
      </form>
    </Card>
  )
}

function ProfileCard() {
  const { user, reload } = useAuth()
  const [fullName, setName] = useState(user?.fullName ?? '')
  const [phone, setPhone] = useState(user?.phone ?? '')
  const m = useMutation({ mutationFn: () => api.patch('/users/me', { fullName: fullName.trim(), phone: phone.trim() || undefined }), onSuccess: async () => { await reload(); toast('Profile saved') } })
  return (
    <Card title="My profile">
      <form className="flex flex-col gap-4" onSubmit={(e) => { e.preventDefault(); m.mutate() }}>
        {m.isError && <ErrorBox error={errorMessage(m.error)} />}
        <Input label="Email" value={user?.email ?? ''} disabled />
        <Input label="Full name" required value={fullName} onChange={(e) => setName(e.target.value)} />
        <Input label="Phone" type="tel" value={phone} onChange={(e) => setPhone(e.target.value)} />
        <div><Button type="submit" loading={m.isPending}>Save profile</Button></div>
      </form>
    </Card>
  )
}

function PasswordCard() {
  const { logout } = useAuth()
  const [cur, setCur] = useState('')
  const [pw, setPw] = useState('')
  const [pw2, setPw2] = useState('')
  const [err, setErr] = useState<string | null>(null)
  const m = useMutation({ mutationFn: () => api.post('/auth/change-password', { currentPassword: cur, newPassword: pw }), onSuccess: async () => { toast('Password changed. Please sign in again.'); await logout() } })
  const submit = (e: FormEvent) => {
    e.preventDefault()
    if (!PASSWORD_RULE.test(pw)) return setErr(PASSWORD_HINT)
    if (pw !== pw2) return setErr('Passwords do not match')
    setErr(null)
    m.mutate()
  }
  return (
    <Card title="Change password">
      <form className="flex flex-col gap-4" onSubmit={submit} noValidate>
        {(err || m.isError) && <ErrorBox error={err ?? errorMessage(m.error)} />}
        <Input label="Current password" type="password" autoComplete="current-password" value={cur} onChange={(e) => setCur(e.target.value)} />
        <Input label="New password" type="password" autoComplete="new-password" hint={PASSWORD_HINT} value={pw} onChange={(e) => setPw(e.target.value)} />
        <Input label="Confirm new password" type="password" autoComplete="new-password" value={pw2} onChange={(e) => setPw2(e.target.value)} />
        <div><Button type="submit" loading={m.isPending}>Change password</Button></div>
      </form>
    </Card>
  )
}
