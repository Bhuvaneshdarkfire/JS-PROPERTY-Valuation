import { Navigate, Route, Routes, useLocation } from 'react-router'
import { useAuth } from './lib/auth'
import { Layout } from './components/Layout'
import { Loading } from './components/ui'
import { LoginPage, ResetPasswordPage } from './pages/LoginPage'
import { DashboardPage } from './pages/DashboardPage'
import { CasesPage } from './pages/CasesPage'
import { CaseFormPage } from './pages/CaseFormPage'
import { CaseDetailPage } from './pages/CaseDetailPage'
import { ReviewQueuePage } from './pages/ReviewQueuePage'
import { CaseTypesPage } from './pages/CaseTypesPage'
import { EngineersPage } from './pages/EngineersPage'
import { AdminsPage } from './pages/AdminsPage'
import { NotificationsPage } from './pages/NotificationsPage'
import { AuditPage } from './pages/AuditPage'
import { SettingsPage } from './pages/SettingsPage'
import { FinanceCompaniesPage } from './pages/FinanceCompaniesPage'

function RequireAdmin({ children }: { children: React.ReactNode }) {
  const { user, ready } = useAuth()
  const loc = useLocation()
  if (!ready) return <Loading label="Starting…" />
  if (!user) return <Navigate to="/login" replace state={{ from: loc.pathname }} />
  return <>{children}</>
}

export default function App() {
  return (
    <Routes>
      <Route path="/login" element={<LoginPage />} />
      <Route path="/reset-password" element={<ResetPasswordPage />} />
      <Route element={<RequireAdmin><Layout /></RequireAdmin>}>
        <Route index element={<DashboardPage />} />
        <Route path="cases" element={<CasesPage />} />
        <Route path="cases/new" element={<CaseFormPage />} />
        <Route path="cases/:id" element={<CaseDetailPage />} />
        <Route path="review" element={<ReviewQueuePage />} />
        <Route path="cases/:id/edit" element={<CaseFormPage />} />
        <Route path="finance-companies" element={<FinanceCompaniesPage />} />
        <Route path="case-types" element={<CaseTypesPage />} />
        <Route path="engineers" element={<EngineersPage />} />
        <Route path="admins" element={<AdminsPage />} />
        <Route path="notifications" element={<NotificationsPage />} />
        <Route path="audit" element={<AuditPage />} />
        <Route path="settings" element={<SettingsPage />} />
        <Route path="*" element={<p className="py-16 text-center text-muted">Page not found.</p>} />
      </Route>
    </Routes>
  )
}
