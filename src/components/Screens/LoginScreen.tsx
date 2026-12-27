import React, { useState } from 'react';
import {
  ArrowRight,
  UserPlus,
  Lock,
  Mail,
  CheckCircle2,
  Eye,
  EyeOff,
} from 'lucide-react';
import { UserRole, UserProfile } from '../../types';
import { signInWithPassword, signOut } from '../../services/authService';
import { DypatilLogo } from '../Common/DypatilLogo';

interface LoginScreenProps {
  onLoginSuccess: (role: UserRole, user?: UserProfile) => void;
  currentUserRole: UserRole;
  systemUsers?: UserProfile[];
  onShowToast: (msg: string) => void;
  onNavigateToRegister?: () => void;
}

export const LoginScreen: React.FC<LoginScreenProps> = ({
  onLoginSuccess,
  currentUserRole,
  systemUsers = [],
  onShowToast,
  onNavigateToRegister,
}) => {
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [showPassword, setShowPassword] = useState(false);
  const [isSubmitting, setIsSubmitting] = useState(false);
  const [accountStatus, setAccountStatus] = useState<
    'pending_admin_approval' | 'rejected' | null
  >(null);
  const [reviewerNote, setReviewerNote] = useState<string | null>(null);

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    setIsSubmitting(true);
    setAccountStatus(null);
    setReviewerNote(null);

    try {
      const result = await signInWithPassword(email, password);
      if (result.status !== 'approved') {
        setAccountStatus(result.status);
        setReviewerNote(result.registrationRequest?.reviewer_note ?? null);
        onShowToast(
          result.status === 'pending_admin_approval'
            ? 'Your registration is awaiting Admin approval.'
            : 'Your registration was not approved. Contact the system Admin.'
        );
        return;
      }

      const profile = result.profile;
      const roleKeys = Array.from(
        new Set(
          (profile.user_role_assignments ?? [])
            .map((assignment) => assignment.roles?.key)
            .filter((key): key is string => Boolean(key))
        )
      );
      if (roleKeys.length !== 1) {
        throw new Error(
          roleKeys.length === 0
            ? 'This account has no assigned system role. Contact the Admin.'
            : 'This account has multiple assigned roles. The institution must confirm the role-selection rule before this account can enter the system.'
        );
      }
      const roleKey = roleKeys[0];
      const roleMap: Record<string, UserRole> = {
        faculty: 'Faculty',
        reporting_officer: 'Reporting Officer',
        reviewing_officer: 'Reviewing Officer',
        admin: 'Admin',
      };
      const role = roleMap[roleKey];
      if (!role) throw new Error('This account has no supported system role.');

      const initials = profile.full_name
        .trim()
        .split(/\s+/)
        .slice(0, 2)
        .map((part) => part[0] ?? '')
        .join('')
        .toUpperCase();

      const user: UserProfile = {
        id: profile.id,
        name: profile.full_name,
        email: profile.official_email,
        officialEmail: profile.official_email,
        personalEmail: profile.personal_email ?? undefined,
        role,
        title: profile.designation ?? '',
        cadre: profile.cadre ?? undefined,
        gender:
          profile.gender === 'Male' ||
          profile.gender === 'Female' ||
          profile.gender === 'Other'
            ? profile.gender
            : undefined,
        department: profile.departments?.name ?? '',
        avatarInitials: initials,
        dob: profile.date_of_birth ?? undefined,
        doj: profile.joining_date ?? undefined,
        experience: {
          inDypec: Number(profile.experience_in_institution ?? 0),
          outside: Number(profile.experience_outside_institution ?? 0),
          industry: Number(profile.industry_experience ?? 0),
          total:
            Number(profile.experience_in_institution ?? 0) +
            Number(profile.experience_outside_institution ?? 0) +
            Number(profile.industry_experience ?? 0),
        },
        qualifications: profile.qualifications ?? undefined,
        specializations: profile.specializations ?? undefined,
        certifications: profile.certifications ?? undefined,
        accountStatus: profile.account_status,
      };

      onLoginSuccess(role, user);
      onShowToast('Welcome back, ' + profile.full_name + '!');
    } catch (error) {
      const message =
        error instanceof Error ? error.message : 'Unable to sign in.';
      onShowToast(message);
    } finally {
      setIsSubmitting(false);
    }
  };

  const handleSignOut = async () => {
    try {
      await signOut();
      setAccountStatus(null);
      setReviewerNote(null);
      setPassword('');
      onShowToast('Signed out.');
    } catch (error) {
      onShowToast(error instanceof Error ? error.message : 'Unable to sign out.');
    }
  };

  return (
    <div className="flex-1 min-h-[calc(100vh-30px)] flex items-center justify-center p-4 sm:p-6 lg:p-8 relative overflow-hidden bg-blue-900">
      {/* 1. UPLOADED CANVA BLUE GRADIENT TEXTURE BACKGROUND (No watermark logo) */}
      <img
        src="/assets/aistudio/canva-blue-gradient-background-texture-MAG8KC9nK-0_c26659bd.webp"
        alt="Blue Gradient Background Texture"
        className="absolute inset-0 w-full h-full object-cover object-center select-none z-0"
      />

      {/* 2. TRANSLUCENT LOGIN CARD CONTAINER */}
      <div className="w-full max-w-4xl bg-white/85 backdrop-blur-xl rounded-3xl shadow-[0_20px_60px_rgba(0,25,80,0.35)] overflow-hidden grid md:grid-cols-12 border border-white/60 relative z-10">
        
        {/* LEFT COLUMN: Academic Branding Hero (Translucent Navy Glass) */}
        <div className="md:col-span-5 bg-gradient-to-b from-[#091E36]/90 via-[#0C2442]/85 to-[#07172B]/90 backdrop-blur-md text-white p-7 sm:p-9 flex flex-col justify-between border-b md:border-b-0 md:border-r border-white/15 relative overflow-hidden">
          <div className="relative z-10 space-y-6">
            {/* Dr. D. Y. Patil College of Engineering Emblem & Institution Name */}
            <div className="flex items-center gap-3">
              <div className="p-1.5 bg-white/15 rounded-xl backdrop-blur-md border border-white/25 shadow-md">
                <DypatilLogo className="w-12 h-12" />
              </div>
              <div>
                <h3 className="text-sm font-bold text-white leading-tight">
                  Dr. D. Y. Patil Pratishthan
                </h3>
                <p className="text-[11px] text-blue-200 mt-0.5">
                  Dr. D. Y. Patil College of Engineering, Akurdi
                </p>
              </div>
            </div>

            <div>
              <h1 className="text-xl sm:text-2xl font-black tracking-tight leading-snug text-white drop-shadow-xs">
                Faculty Performance Evaluation &<br />
                Appraisal System
              </h1>
              <p className="mt-2 text-xs text-blue-200 font-medium">
                Department of Artificial Intelligence and Data Science
              </p>
            </div>

            {/* Feature Bullets (Cleaned of removed sections) */}
            <div className="space-y-2.5 text-xs text-slate-200">
              <div className="flex items-center gap-2">
                <CheckCircle2 className="w-4 h-4 text-emerald-400 shrink-0" />
                <span>Real-Time Department Intelligence & Analytics</span>
              </div>
              <div className="flex items-center gap-2">
                <CheckCircle2 className="w-4 h-4 text-emerald-400 shrink-0" />
                <span>Audited Proof & Evidence Verification Locker</span>
              </div>
            </div>
          </div>

          <div className="relative z-10 pt-6 mt-6 border-t border-white/15">
            <p className="text-[11px] text-blue-200 mb-2 font-semibold">New Faculty Member?</p>
            {onNavigateToRegister && (
              <button
                type="button"
                onClick={onNavigateToRegister}
                className="w-full py-2.5 px-3.5 bg-blue-600/90 hover:bg-blue-500 text-white rounded-xl text-xs font-bold transition flex items-center justify-center gap-2 border border-blue-300/40 shadow-sm cursor-pointer"
              >
                <UserPlus className="w-4 h-4" />
                <span>Register New Faculty Account</span>
              </button>
            )}
          </div>
        </div>

        {/* RIGHT COLUMN: Sign-in Form (Translucent Frosted Glass) */}
        <div className="md:col-span-7 p-7 sm:p-10 flex flex-col justify-center bg-white/90 backdrop-blur-xl text-slate-900">
          <div>
            <h2 className="text-2xl font-black text-slate-900 tracking-tight">
              Welcome, Please Sign In
            </h2>
            <p className="text-xs text-slate-600 mt-1">
              Enter your institutional credentials to access your appraisal forms and KPI metrics
            </p>
          </div>

          {accountStatus && (
            <div className="mt-4 rounded-xl border border-amber-300 bg-amber-50 p-4 text-xs text-amber-950">
              <p className="font-bold">
                {accountStatus === 'pending_admin_approval'
                  ? 'Registration pending Admin approval'
                  : 'Registration not approved'}
              </p>
              <p className="mt-1">
                {accountStatus === 'pending_admin_approval'
                  ? 'Your account has been created with the Faculty role. Faculty forms and records remain unavailable until an Admin approves the registration.'
                  : 'Your Faculty account is not approved. Please contact the institutional Admin.'}
              </p>
              {reviewerNote && <p className="mt-2">Admin note: {reviewerNote}</p>}
              <button
                type="button"
                onClick={handleSignOut}
                className="mt-3 font-bold underline"
              >
                Sign out
              </button>
            </div>
          )}

          <form className="mt-6 space-y-4" onSubmit={handleSubmit}>
            <div>
              <label className="block text-xs font-bold text-slate-700 uppercase tracking-wider mb-1.5">
                Official Institutional Email (User ID)
              </label>
              <div className="relative">
                <Mail className="w-4 h-4 text-slate-400 absolute left-3 top-3" />
                <input
                  type="email"
                  required
                  value={email}
                  onChange={(e) => setEmail(e.target.value)}
                  placeholder="institutional email"
                  className="w-full pl-9 pr-3.5 py-2.5 text-xs rounded-lg border border-slate-300 bg-white focus:outline-none focus:ring-2 focus:ring-blue-600 focus:border-transparent transition font-medium text-slate-900 shadow-2xs"
                />
              </div>
            </div>

            <div>
              <div className="flex items-center justify-between mb-1.5">
                <label className="block text-xs font-bold text-slate-700 uppercase tracking-wider">
                  Password
                </label>
                <button
                  type="button"
                  onClick={() =>
                    onShowToast(
                      'Please contact Department HoD or College IT administrator to reset your password.'
                    )
                  }
                  className="text-xs text-blue-700 hover:text-blue-900 font-semibold cursor-pointer"
                >
                  Forgot password?
                </button>
              </div>
              <div className="relative">
                <Lock className="w-4 h-4 text-slate-400 absolute left-3 top-3" />
                <input
                  type={showPassword ? 'text' : 'password'}
                  required
                  value={password}
                  onChange={(e) => setPassword(e.target.value)}
                  placeholder="Enter your security password"
                  className="w-full pl-9 pr-10 py-2.5 text-xs rounded-lg border border-slate-300 bg-white focus:outline-none focus:ring-2 focus:ring-blue-600 focus:border-transparent transition font-medium text-slate-900 shadow-2xs"
                />
                <button
                  type="button"
                  onClick={() => setShowPassword(!showPassword)}
                  className="absolute right-3 top-2.5 text-slate-400 hover:text-slate-700 cursor-pointer"
                  title={showPassword ? 'Hide password' : 'Show password'}
                >
                  {showPassword ? (
                    <EyeOff className="w-4 h-4" />
                  ) : (
                    <Eye className="w-4 h-4" />
                  )}
                </button>
              </div>
            </div>

            <button
              type="submit"
              disabled={isSubmitting}
              className="w-full py-2.5 px-4 bg-[#0F2744] hover:bg-blue-800 disabled:opacity-60 text-white font-bold rounded-lg shadow-md hover:shadow-lg transition flex items-center justify-center gap-2 text-xs mt-3 cursor-pointer"
            >
              <span>{isSubmitting ? 'Signing in…' : 'Sign In'}</span>
              <ArrowRight className="w-4 h-4" />
            </button>

            {onNavigateToRegister && (
              <div className="pt-2 text-center">
                <button
                  type="button"
                  onClick={onNavigateToRegister}
                  className="text-xs font-bold text-blue-700 hover:text-blue-900 flex items-center justify-center gap-1.5 mx-auto cursor-pointer"
                >
                  <UserPlus className="w-3.5 h-3.5" />
                  <span>New Faculty? Create an Account</span>
                </button>
              </div>
            )}
          </form>

          {/* Secure Institutional Access Notice */}
          <div className="mt-6 pt-4 border-t border-slate-200 text-center">
            <p className="text-[11px] text-slate-500">
              Institutional security protocol: Unauthorized access is strictly prohibited and audited.
            </p>
          </div>
        </div>

      </div>
    </div>
  );
};
