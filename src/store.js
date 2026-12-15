// ALL data + business logic (Supabase). Screens only use the useApp() API.
import React, { createContext, useCallback, useContext, useEffect, useRef, useState } from 'react';
import { Platform } from 'react-native';
import 'react-native-url-polyfill/auto';
import AsyncStorage from '@react-native-async-storage/async-storage';
import { createClient } from '@supabase/supabase-js';
import * as FileSystem from 'expo-file-system';
import * as SecureStore from 'expo-secure-store';
import * as ImageManipulator from 'expo-image-manipulator';
import { decode } from 'base64-arraybuffer';
import { registerForPush } from './push';
import { SUPABASE_URL, SUPABASE_ANON_KEY } from './config';

export const DEPTS = ['Electrical', 'Mechanical', 'Civil', 'Communications', 'Architecture'];
export const TYPES = ['Full-Time', 'Part-Time', 'Freelance', 'Internship'];
export const STATUSES = ['Submitted', 'Received', 'Viewed', 'Shortlisted', 'Interview', 'Accepted', 'Rejected', 'Withdrawn'];
export const LEVELS = ['Beginner', 'Intermediate', 'Advanced', 'Expert'];
export const DEFAULT_SETTINGS = { featured_enabled: false, featured_price: 300, ads_enabled: false, enforce_packages: false, packages: [], cv_max_mb: 2, featured_credit_cost: 1, default_company_users: 1 }; // real values come from app_settings
// verification documents an engineer can send (the code is what the database stores in verify_name)
export const VERIFY_KINDS = [['syndicate', 'Syndicate card'], ['graduation', 'Graduation certificate'], ['university_id', 'University ID']];
export const verifyKindLabel = (k) => (VERIFY_KINDS.find((x) => x[0] === k) || [k, k || 'Document'])[1];
// when the engineer can start (text only; the filter values are what the database stores in available_in)
export const AVAILABLE = [['now', 'Available now'], ['1_month', 'Within a month'], ['2_months_plus', 'After 2+ months']];
export const availableLabel = (k) => (AVAILABLE.find((x) => x[0] === k) || [k, ''])[1];

// Session tokens live in the phone's secure storage. SecureStore caps each item at 2KB,
// so the value is split into small chunks. Existing sessions in AsyncStorage are moved over once.
const CHUNK = 400; // characters; at most 4 bytes each, so always under 2KB
const SecureAdapter = {
  async getItem(key) {
    const n = await SecureStore.getItemAsync(key + '_n');
    if (n == null) {
      const old = await AsyncStorage.getItem(key);
      if (old != null) { await SecureAdapter.setItem(key, old); await AsyncStorage.removeItem(key); }
      return old;
    }
    let out = '';
    for (let i = 0; i < Number(n); i++) out += (await SecureStore.getItemAsync(`${key}_${i}`)) ?? '';
    return out;
  },
  async setItem(key, value) {
    await SecureAdapter.removeItem(key);
    const parts = value.match(new RegExp(`[\\s\\S]{1,${CHUNK}}`, 'g')) || [];
    await SecureStore.setItemAsync(key + '_n', String(parts.length));
    for (let i = 0; i < parts.length; i++) await SecureStore.setItemAsync(`${key}_${i}`, parts[i]);
  },
  async removeItem(key) {
    const n = Number((await SecureStore.getItemAsync(key + '_n')) || 0);
    for (let i = 0; i < n; i++) await SecureStore.deleteItemAsync(`${key}_${i}`);
    await SecureStore.deleteItemAsync(key + '_n');
  },
};
export const supabase = createClient(SUPABASE_URL, SUPABASE_ANON_KEY, {
  auth: { storage: SecureAdapter, autoRefreshToken: true, persistSession: true, detectSessionInUrl: false },
});

// user-facing text only: never show raw database messages
const friendly = (m = '') => {
  if (/row-level security|permission denied/i.test(m)) return 'You do not have permission to do that.';
  if (/duplicate key|unique/i.test(m)) return 'This already exists.';
  if (/invalid login|invalid credentials/i.test(m)) return 'Email or password is incorrect.';
  if (/already registered|already been registered/i.test(m)) return 'This email already has an account.';
  if (/email not confirmed/i.test(m)) return 'Please confirm your email first. Check your inbox.';
  if (/network|fetch|failed to/i.test(m)) return 'Network problem. Check your connection and try again.';
  return 'Something went wrong. Please try again.';
};
const fail = (msg) => ({ ok: false, msg: friendly(msg) });
const cleanTerm = (s) => String(s || '').replace(/[,()*%_\\]/g, ' ').trim();
// columns the app may read from profiles (verification file paths are excluded on purpose)
const PROFILE_COLS = 'id,role,name,company,company_id,linkedin,dept,title,city,exp,skills,skill_levels,summary,has_cv,cv_public,verified,specialization,suspended,current_company,avatar_path,push_enabled,university,grad_year,looking,available_in,relocate';
// sends the queued job-match notifications in batches (the server also does this every minute when pg_cron is on)
const drainMatches = async () => {
  for (let i = 0; i < 40; i++) {
    const { data, error } = await supabase.rpc('drain_job_matches', { p_batch: 500 });
    if (error || !data) break;
  }
};
const safeName = (s) => (s || 'file').replace(/[^\w.\-]/g, '_');

const mapUser = (p, c) => ({
  id: p.id, role: p.role, name: p.name, company: p.company, linkedin: p.linkedin,
  dept: p.dept, specialization: p.specialization || '', title: p.title, city: p.city, exp: p.exp || 0,
  skills: p.skills || [], skillLevels: p.skill_levels || {}, summary: p.summary || '',
  hasCv: !!p.has_cv, cv: null, cvPath: null, cvPublic: p.cv_public, verified: p.verified, verifyPath: p.verify_path,
  suspended: !!p.suspended, currentCompany: p.current_company || '', companyId: p.company_id || null,
  university: p.university || '', gradYear: p.grad_year || null,
  looking: !!p.looking, availableIn: p.available_in || null, relocate: !!p.relocate,
  avatarUrl: p.avatar_path ? supabase.storage.from('avatars').getPublicUrl(p.avatar_path).data.publicUrl : null, phone: c?.phone, email: c?.email, share: c?.share ?? false, pushEnabled: p.push_enabled ?? true,
});
const mapJob = (j) => ({
  id: j.id, hrId: j.hr_id, title: j.title, company: j.company, dept: j.dept, specialization: j.specialization || '',
  city: j.city, exp: j.exp || 0, type: j.type, limit: j.limit_count, open: j.open, featured: j.featured,
  date: j.created_on, desc: j.description, reqs: j.requirements,
  requiredSkills: j.required_skills || [], published: j.published,
  companyId: j.company_id || null, expiresOn: j.expires_on || null, isFree: !!j.is_free, featuredUntil: j.featured_until || null,
});
const mapHist = (h) => ({ id: h.id, appId: h.application_id, status: h.status, at: h.created_at });
const mapApp = (a) => ({ id: a.id, jobId: a.job_id, userId: a.user_id, status: a.status, date: a.created_on, cvPath: a.cv_path });
const mapNote = (n) => ({ id: n.id, userId: n.user_id, text: n.text, date: n.created_on, readAt: n.read_at });
const mapPortfolio = (x) => ({ id: x.id, userId: x.user_id, kind: x.kind, title: x.title, url: x.url,
  filePath: x.file_path, fileName: x.file_name, isPublic: x.is_public, date: (x.created_at || '').slice(0, 10) });
const mapExp = (x) => ({ id: x.id, userId: x.user_id, kind: x.kind, title: x.title, org: x.organization,
  start: x.start_date, end: x.end_date, current: x.is_current, desc: x.description || '' });
const mapAd = (x) => ({ id: x.id, title: x.title, body: x.body || '', link: x.link || '', active: x.active });
const mapSub = (x) => ({ id: x.id, hrId: x.hr_id, name: x.package_name, jobs: x.jobs_limit, cvs: x.cvs_limit, ends: x.ends_on, status: x.status });
const mapReport = (x) => ({ id: x.id, reporterId: x.reporter_id, targetUserId: x.target_user_id, jobId: x.job_id, reason: x.reason, status: x.status, date: x.created_on });
const mapFeat = (x) => ({ id: x.id, jobId: x.job_id, hrId: x.hr_id, status: x.status, date: x.created_on, fee: x.fee || 0 });
// form "YYYY-MM" -> DB row
const expRow = (x) => ({
  kind: x.kind, title: x.title, organization: x.org,
  start_date: x.start + '-01',
  end_date: x.current || !x.end ? null : x.end + '-01',
  is_current: !!x.current, description: x.desc || '',
});

export const PAGE_SIZE = 20;
const Ctx = createContext();
export const useApp = () => useContext(Ctx);

export function AppProvider({ children }) {
  const [uid, setUid] = useState(null);
  const [ready, setReady] = useState(false);
  const [users, setUsers] = useState([]);
  const [jobs, setJobs] = useState([]);
  const [apps, setApps] = useState([]);
  const [notes, setNotes] = useState([]);
  const [portfolio, setPortfolio] = useState([]);
  const [experiences, setExperiences] = useState([]);
  const [settings, setSettings] = useState(DEFAULT_SETTINGS);
  const [ads, setAds] = useState([]);
  const [subs, setSubs] = useState([]);
  const [reports, setReports] = useState([]);
  const [feats, setFeats] = useState([]);
  const [saved, setSaved] = useState([]);
  const [history, setHistory] = useState([]);
  const [searches, setSearches] = useState([]);
  const [viewed, setViewed] = useState([]);
  const [audit, setAudit] = useState([]);
  const [loadError, setLoadError] = useState(null);
  const [extra, setExtra] = useState([]); // people opened on demand (profile pages, company pages)
  const [contactReqs, setContactReqs] = useState([]);
  const [myCompany, setMyCompany] = useState(null);
  const [membership, setMembership] = useState(null);
  const pushToken = useRef(null);

  const load = useCallback(async (id) => {
    if (!id) {
      setUsers([]); setJobs([]); setApps([]); setNotes([]); setPortfolio([]); setExperiences([]);
      setAds([]); setSubs([]); setReports([]); setFeats([]); setSaved([]); setHistory([]); setSearches([]); setViewed([]); setAudit([]); setContactReqs([]); setMyCompany(null); setMembership(null); setSettings(DEFAULT_SETTINGS);
      return;
    }
    // Only the people this user needs: themselves, the companies behind their jobs, and applicants to their jobs.
    const [me0, hrs, appUsers] = await Promise.all([
      supabase.from('profiles').select('role').eq('id', id).maybeSingle(),
      supabase.from('jobs').select('hr_id'),
      supabase.from('applications').select('user_id'),
    ]);
    const isAdmin = me0.data?.role === 'admin';
    const ids = [...new Set([id, ...(hrs.data || []).map((x) => x.hr_id), ...(appUsers.data || []).map((x) => x.user_id)])];
    // phase 1: the five tables the first screen shows. The app can open as soon as they land.
    const [p, c, j, a, n] = await Promise.all([
      isAdmin ? supabase.from('profiles').select(PROFILE_COLS).limit(1000) : supabase.from('profiles').select(PROFILE_COLS).in('id', ids),
      isAdmin ? supabase.from('contacts').select('*').limit(1000) : supabase.from('contacts').select('*').in('user_id', ids),
      supabase.from('jobs').select('*').order('created_on', { ascending: false }),
      supabase.from('applications').select('*'),
      supabase.from('notifications').select('*').eq('user_id', id).order('created_at', { ascending: false }),
    ]);
    const cmap = Object.fromEntries((c.data || []).map((x) => [x.user_id, x]));
    // company side (HR) or engineer side: requests, and the company dashboard for HR
    const myRole = (p.data || []).find((x) => x.id === id)?.role;
    setUsers((p.data || []).map((x) => mapUser(x, cmap[x.id])));
    setJobs((j.data || []).map(mapJob));
    setApps((a.data || []).map(mapApp));
    setNotes((n.data || []).map(mapNote));
    setLoadError([p, c, j, a, n].find((x) => x.error) ? 'Some data did not load.' : null);
    setReady(true);   // the first screen has what it needs; the rest fills in behind it
    // phase 2: everything else
    const [pf, ex, st, ad, sb, rp, fr, sv, hs, sr, cvv, al, mc, mem] = await Promise.all([
      supabase.from('portfolio_items').select('*').order('created_at', { ascending: false }),
      supabase.from('experiences').select('*').order('start_date', { ascending: false }),
      supabase.from('app_settings').select('*'),
      supabase.from('ads').select('*').order('created_at', { ascending: false }),
      supabase.from('subscriptions').select('*').order('created_at', { ascending: false }),
      supabase.from('reports').select('*').order('created_on', { ascending: false }),
      supabase.from('featured_requests').select('*').order('created_on', { ascending: false }),
      supabase.from('saved_jobs').select('*'),
      supabase.from('application_status_history').select('*').order('created_at', { ascending: true }),
      supabase.from('saved_searches').select('*'),
      supabase.from('cv_views').select('application_id'),
      supabase.from('audit_log').select('*').order('created_at', { ascending: false }).limit(40),
      supabase.rpc('my_cv'),   // the CV file name and path are private: only the owner reads them, through a function
      myRole === 'engineer' ? supabase.rpc('my_membership') : Promise.resolve({ data: null }),   // a team, if they are in one
    ]);
    setUsers((p.data || []).map((x) => {
      const u = mapUser(x, cmap[x.id]);
      return x.id === id && mc.data ? { ...u, cv: mc.data.name || null, cvPath: mc.data.path || null } : u;
    }));
    setPortfolio((pf.data || []).map(mapPortfolio));
    setExperiences((ex.data || []).map(mapExp));
    const sm = Object.fromEntries((st.data || []).map((r) => [r.key, r.value]));
    setSettings({ ...DEFAULT_SETTINGS, ...sm });
    setAds((ad.data || []).map(mapAd));
    setSubs((sb.data || []).map(mapSub));
    setReports((rp.data || []).map(mapReport));
    setFeats((fr.data || []).map(mapFeat));
    setSaved((sv.data || []).map((x) => x.job_id));
    setHistory((hs.data || []).map(mapHist));
    setSearches(sr.data || []);
    setViewed((cvv.data || []).map((x) => x.application_id));
    setAudit(al.data || []);
    setMembership(mem.data && mem.data.status && mem.data.status !== 'none' ? mem.data : null);
    const [rq, mco] = await Promise.all([
      myRole === 'hr' ? supabase.rpc('company_requests') : myRole === 'engineer' ? supabase.rpc('engineer_requests') : Promise.resolve({ data: [] }),
      myRole === 'hr' || mem.data?.status === 'approved' ? supabase.rpc('my_company') : Promise.resolve({ data: null }),
    ]);
    setContactReqs(Array.isArray(rq.data) ? rq.data : []);
    setMyCompany(mco.data && mco.data.ok ? mco.data : null);
    const failed = [p, c, j, a, n, pf, ex, st, ad, sb, rp, fr, sv, hs, sr, cvv, al, mc, mem].find((x) => x.error);
    setLoadError(failed ? 'Some data did not load.' : null);
  }, []);

  useEffect(() => {
    let alive = true;
    const sync = async (session) => {
      const id = session?.user?.id || null;
      if (alive) setUid(id);
      await load(id);
    };
    supabase.auth.getSession()
      .then(({ data }) => sync(data?.session || null))
      .catch(() => sync(null))
      .finally(() => { if (alive) setReady(true); });
    const { data: sub } = supabase.auth.onAuthStateChange((_e, s) => sync(s));
    return () => { alive = false; sub.subscription.unsubscribe(); };
  }, [load]);

  // Realtime: a new notification refreshes the bell without reloading everything.
  // (Enable Realtime for the notifications table in Supabase: Database > Replication.)
  useEffect(() => {
    if (!uid) return;
    const ch = supabase.channel('notes-' + uid)
      .on('postgres_changes', { event: '*', schema: 'public', table: 'notifications', filter: `user_id=eq.${uid}` },
        (payload) => {
          if (payload?.eventType === 'DELETE') {
            const gone = payload?.old?.id;
            if (gone) setNotes((ns) => ns.filter((n) => n.id !== gone));
            return;
          }
          if (!payload?.new?.id) return;
          const note = mapNote(payload.new);
          setNotes((ns) => (ns.some((n) => n.id === note.id) ? ns.map((n) => (n.id === note.id ? note : n)) : [note, ...ns]));
        })
      .subscribe();
    return () => { supabase.removeChannel(ch); };
  }, [uid]);

  useEffect(() => {
    if (!uid) return;
    registerForPush().then(async (token) => {
      if (!token) return;
      pushToken.current = token;
      await supabase.from('push_tokens').upsert({ user_id: uid, token, platform: Platform.OS }, { onConflict: 'token' });
    });
  }, [uid]);

  const me = users.find((u) => u.id === uid) || null;

  // after a write: either wait for the full reload (default) or let it run behind the screen
  const refresh = () => { load(uid).catch(() => {}); };
  const rpc = async (fn, args, opts) => {
    const { data, error } = await supabase.rpc(fn, args);
    if (error) return fail(error.message);
    if (opts && opts.bg) refresh(); else await load(uid);
    return data ?? { ok: true };
  };
  const run = async (q, opts) => {
    const { error } = await q;
    if (error) return fail(error.message);
    if (opts && opts.bg) refresh(); else await load(uid);
    return { ok: true };
  };
  const uploadFile = async (bucket, path, uri, mime) => {
    const b64 = await FileSystem.readAsStringAsync(uri, { encoding: FileSystem.EncodingType.Base64 });
    const { error } = await supabase.storage.from(bucket).upload(path, decode(b64), { contentType: mime, upsert: false });
    return error ? fail(error.message) : { ok: true };
  };

  const userOf = (id) => users.find((u) => u.id === id) || extra.find((u) => u.id === id);
  const jobOf = (id) => jobs.find((j) => j.id === id);

  const api = {
    ready, me, users, jobs, apps, notes, portfolio, experiences, settings, ads,
    contactReqs, myCompany, membership,
    requestContact: (engineerId, jobId, msg) => rpc('request_contact', { p_engineer: engineerId, p_job: jobId || null, p_msg: msg || null }),
    respondContact: async (id, accept) => {
      const res = await rpc('respond_contact', { p_id: id, p_accept: !!accept }, { bg: true });
      if (res.ok) setContactReqs((rs) => rs.map((r) => (r.id === id ? { ...r, status: accept ? 'accepted' : 'declined' } : r)));
      return res;
    },
    adminGrantPack: (companyId, planCode, ref) => rpc('admin_grant_pack', { p_company: companyId, p_plan: planCode, p_ref: ref || null }),
    adminAssignOffice: (companyId, planCode, months) => rpc('admin_assign_office', { p_company: companyId, p_plan: planCode, p_months: months || 1 }),
    // company teams: an engineer asks to post for their team, the owner approves (seats are checked on the server)
    requestMembership: (companyName) => rpc('request_membership', { p_company: companyName }),
    adminMembers: () => supabase.rpc('admin_members').then(({ data, error }) => (error ? fail(error.message) : { ok: true, rows: data || [] })),
    approveMember: (companyId, userId, role) => rpc('approve_member', { p_company: companyId, p_user: userId, p_role: role || 'poster' }),
    removeMember: (companyId, userId) => rpc('remove_member', { p_company: companyId, p_user: userId }),
    adminUnfeature: (jobId) => rpc('admin_unfeature', { p_job: jobId }),
    jobStats: (jobId) => supabase.rpc('job_stats', { p_job: jobId }).then(({ data, error }) => (error ? fail(error.message) : data)),
    companyArchive: () => supabase.rpc('company_archive').then(({ data, error }) => (error ? fail(error.message) : { ok: true, rows: data || [] })),
    // view counters (fire and forget: a failed count must never bother the person)
    logJobView: (jobId) => { supabase.rpc('log_job_view', { p_job: jobId }).then(() => {}, () => {}); },
    logProfileView: (userId) => { supabase.rpc('log_profile_view', { p_user: userId }).then(() => {}, () => {}); },
    // company screen data (name is fixed; LinkedIn and logo can be edited by the company)
    companyDetails: async () => {
      if (!myCompany?.id) return null;
      const { data } = await supabase.from('companies').select('id,name,linkedin,logo_path,verified').eq('id', myCompany.id).maybeSingle();
      return data ? { ...data, logoUrl: data.logo_path ? supabase.storage.from('avatars').getPublicUrl(data.logo_path).data.publicUrl : null } : null;
    },
    updateCompany: async ({ linkedin }) => {
      const { error } = await supabase.from('companies').update({ linkedin: (linkedin || '').trim() || null }).eq('id', myCompany?.id);
      await load(uid);
      return error ? fail(error.message) : { ok: true };
    },
    uploadCompanyLogo: async (rawUri) => {
      const m = await ImageManipulator.manipulateAsync(rawUri, [{ resize: { width: 200 } }], { compress: 0.6, format: ImageManipulator.SaveFormat.JPEG });
      const path = `${uid}/company-logo-${Date.now()}.jpg`;
      const up = await uploadFile('avatars', path, m.uri, 'image/jpeg');
      if (!up.ok) return up;
      const { error } = await supabase.from('companies').update({ logo_path: path }).eq('id', myCompany?.id);
      await load(uid);
      return error ? fail(error.message) : { ok: true };
    },
    // prices, pack sizes and limits come from the plans table: nothing is typed into the app
    fetchPlans: async () => {
      const { data, error } = await supabase.from('plans').select('*').eq('active', true).order('sort');
      return error ? fail(error.message) : { ok: true, rows: data || [] };
    },
    // ----- owner: plans, companies, verification files -----
    adminPlans: async () => {
      const { data, error } = await supabase.from('plans').select('*').order('sort');
      return error ? fail(error.message) : { ok: true, rows: data || [] };
    },
    adminSavePlan: async (code, f) => {
      const { error } = await supabase.from('plans').update(f).eq('code', code);
      return error ? fail(error.message) : { ok: true };
    },
    adminCompanies: async () => {
      const { data, error } = await supabase.from('companies').select('id,name,linkedin,verified').order('name').limit(300);
      return error ? fail(error.message) : { ok: true, rows: data || [] };
    },
    adminSetCompanyVerified: async (id, v) => {
      const { error } = await supabase.from('companies').update({ verified: !!v }).eq('id', id);
      return error ? fail(error.message) : { ok: true };
    },
    unread: notes.filter((n) => !n.readAt).length, loadError, reload: () => load(uid),
    // first-launch screen "Try again": read the session again and load everything
    retryBoot: async () => {
      const { data } = await supabase.auth.getSession();
      const id = data?.session?.user?.id || null;
      setUid(id);
      try { await load(id); } catch (e) { /* the screens show their own error banner */ }
      setReady(true);
    },
    markAllRead: async () => {
      const { error } = await supabase.rpc('mark_notifications_read', {});
      if (error) return fail(error.message);
      const now = new Date().toISOString();
      setNotes((ns) => ns.map((n) => (n.readAt ? n : { ...n, readAt: now })));
      return { ok: true };
    },
    subscriptions: subs, reports, featuredRequests: feats, saved, history, searches, viewedApps: viewed, audit,
    userOf, jobOf,
    activeCount: (jobId) => apps.filter((a) => a.jobId === jobId && a.status !== 'Withdrawn').length,

    // ----- auth -----
    signIn: async (email, password) => {
      const { error } = await supabase.auth.signInWithPassword({ email: email.trim(), password });
      return error ? fail(error.message) : { ok: true };
    },
    signUp: async (email, password, meta) => {
      const { data, error } = await supabase.auth.signUp({ email: email.trim(), password, options: { data: meta } });
      if (error) return fail(error.message);
      return { ok: true, session: !!data.session, msg: data.session ? '' : 'Enter the 6-digit code we emailed you.' };
    },
    // the code that arrives by email after signUp: it confirms the address and signs the account in
    verifySignup: async (email, code) => {
      const { error } = await supabase.auth.verifyOtp({ email: email.trim(), token: code.trim(), type: 'signup' });
      return error ? fail(error.message) : { ok: true };
    },
    resendSignup: async (email) => {
      const { error } = await supabase.auth.resend({ type: 'signup', email: email.trim() });
      return error ? fail(error.message) : { ok: true };
    },
    logout: async () => {
      if (pushToken.current) await supabase.from('push_tokens').delete().eq('token', pushToken.current);
      return supabase.auth.signOut();
    },
    deleteAccount: async () => {
      const { error } = await supabase.functions.invoke('delete-account', { body: {} });
      if (error) return fail(error.message);
      await supabase.auth.signOut();
      return { ok: true };
    },

    // ----- profile -----
    updateProfile: async (f) => {
      const r = await run(supabase.from('profiles').update({
        name: f.name, title: f.title || null, city: f.city || null, exp: f.exp || 0, summary: f.summary || '',
        dept: f.dept || null, specialization: f.specialization || '', skills: f.skills || [],
        skill_levels: f.skillLevels || {}, company: f.company || null, linkedin: f.linkedin || null,
        current_company: f.currentCompany || null,
        university: f.university || null, grad_year: f.gradYear ? +f.gradYear : null,
        ...(me?.role === 'engineer' ? { looking: !!f.looking, available_in: f.availableIn || null, relocate: !!f.relocate } : {}),
      }).eq('id', uid), { bg: true });
      if (!r.ok) return r;
      const r2 = await run(supabase.from('contacts').update({ phone: f.phone || null }).eq('user_id', uid), { bg: true });
      if (r2.ok) setUsers((list) => list.map((u) => (u.id !== uid ? u : { ...u,
        name: f.name, title: f.title || '', city: f.city || '', exp: f.exp || 0, summary: f.summary || '',
        dept: f.dept || null, specialization: f.specialization || '', skills: f.skills || [],
        skillLevels: f.skillLevels || {}, company: f.company || null, linkedin: f.linkedin || null,
        currentCompany: f.currentCompany || '', phone: f.phone || null,
        ...(me?.role === 'engineer' ? { looking: !!f.looking, availableIn: f.availableIn || null, relocate: !!f.relocate } : {}) })));
      return r2;
    },
    uploadAvatar: async (rawUri) => {
      // shrink photos to 200px, quality 60%, before upload
      const m = await ImageManipulator.manipulateAsync(rawUri, [{ resize: { width: 200 } }],
        { compress: 0.6, format: ImageManipulator.SaveFormat.JPEG });
      const uri = m.uri;
      const path = `${uid}/avatar-${Date.now()}.jpg`;
      const up = await uploadFile('avatars', path, uri, 'image/jpeg');
      if (!up.ok) return up;
      return run(supabase.from('profiles').update({ avatar_path: path }).eq('id', uid));
    },
    toggleSave: async (jobId) => {
      const on = saved.includes(jobId);
      const res = await run(on
        ? supabase.from('saved_jobs').delete().eq('user_id', uid).eq('job_id', jobId)
        : supabase.from('saved_jobs').insert({ user_id: uid, job_id: jobId }), { bg: true });
      if (res.ok) setSaved((list) => (on ? list.filter((x) => x !== jobId) : [...list, jobId]));
      return res;
    },
    setPushEnabled: (v) => run(supabase.from('profiles').update({ push_enabled: v }).eq('id', uid)),
    uploadCv: async (asset) => {
      const maxMb = Number(settings.cv_max_mb) || DEFAULT_SETTINGS.cv_max_mb;
      if (asset.size && asset.size > maxMb * 1024 * 1024) return { ok: false, msg: `The CV is too big. The maximum is ${maxMb} MB.` };
      const path = `${uid}/${Date.now()}-${safeName(asset.name)}`;
      const up = await uploadFile('cvs', path, asset.uri, asset.mimeType || 'application/octet-stream');
      if (!up.ok) return up;
      const old = me?.cvPath;
      const res = await run(supabase.from('profiles').update({ cv_path: path, cv_name: asset.name }).eq('id', uid));
      // delete the previous CV only if no application still points at it (applications keep their snapshot)
      if (res.ok && old) {
        const { count } = await supabase.from('applications').select('id', { count: 'exact', head: true }).eq('cv_path', old);
        if (!count) await supabase.storage.from('cvs').remove([old]);
      }
      return res;
    },
    // kind: 'syndicate' | 'graduation' | 'university_id'. The file is uploaded first, then the database checks it and moves the account to review.
    submitVerification: async (kind, asset) => {
      const path = `${uid}/${Date.now()}-${safeName(asset.name)}`;
      const up = await uploadFile('verification', path, asset.uri, asset.mimeType || 'application/octet-stream');
      if (!up.ok) return up;
      const r = await rpc('submit_verification', { p_kind: kind, p_path: path });
      if (!r.ok) await supabase.storage.from('verification').remove([path]);   // do not leave a file nobody points to
      return r;
    },
    hrResubmit: (linkedin) => rpc('hr_resubmit', { p_linkedin: linkedin }),
    // owner side: what kind of document, and a short-lived link to open it
    verifyInfo: async (userId) => {
      const { data, error } = await supabase.rpc('admin_verify_path', { p_user: userId });
      return error || !data?.ok ? null : { kind: data.name || null, hasFile: !!data.path };
    },
    verifyDocUrl: async (userId) => {
      const { data, error } = await supabase.rpc('admin_verify_path', { p_user: userId });
      if (error || !data?.path) return null;
      const { data: s, error: e2 } = await supabase.storage.from('verification').createSignedUrl(data.path, 300);
      return e2 ? null : s.signedUrl;
    },
    fileUrl: async (bucket, path) => {
      if (!path) return null;
      const { data, error } = await supabase.storage.from(bucket).createSignedUrl(path, 300);
      return error ? null : data.signedUrl;
    },

    // ----- portfolio & experience -----
    addPortfolioLink: async ({ title, url, isPublic }) => {
      let u = url.trim();
      if (!/^https?:\/\//i.test(u)) u = 'https://' + u;
      return run(supabase.from('portfolio_items').insert({ user_id: uid, kind: 'link', title, url: u, is_public: isPublic }));
    },
    addPortfolioFile: async (asset, { title, isPublic }) => {
      const path = `${uid}/${Date.now()}-${safeName(asset.name)}`;
      const up = await uploadFile('portfolio', path, asset.uri, asset.mimeType || 'application/octet-stream');
      if (!up.ok) return up;
      return run(supabase.from('portfolio_items').insert({
        user_id: uid, kind: 'file', title, file_path: path, file_name: asset.name, is_public: isPublic }));
    },
    setPortfolioPublic: (x, v) => run(supabase.from('portfolio_items').update({ is_public: v }).eq('id', x.id)),
    deletePortfolio: async (x) => {
      if (x.filePath) await supabase.storage.from('portfolio').remove([x.filePath]);
      return run(supabase.from('portfolio_items').delete().eq('id', x.id));
    },
    addExperience: (x) => run(supabase.from('experiences').insert({ ...expRow(x), user_id: uid })),
    updateExperience: (id, x) => run(supabase.from('experiences').update(expRow(x)).eq('id', id)),
    deleteExperience: (id) => run(supabase.from('experiences').delete().eq('id', id)),

    // ----- jobs & applications -----
    apply: (jobId) => rpc('apply_job', { p_job: jobId }, { bg: true }),
    withdraw: (appId) => rpc('withdraw_application', { p_app: appId }),
    setStatus: (appId, status) => rpc('set_status', { p_app: appId, p_status: status }),
    markCvViewed: (appId) => rpc('view_cv', { p_app: appId }),
    downloadAllCvs: async (jobId) => {
      const { data, error } = await supabase.functions.invoke('cv-zip', { body: { jobId } });
      if (error) return fail(error.message);
      return { ok: true, base64: data.data, name: data.name };
    },
    postJob: (j) => rpc('post_job', { p_job: {
      title: j.title, desc: j.desc, reqs: j.reqs, dept: j.dept, specialization: j.specialization,
      type: j.type, city: j.city, exp: j.exp, limit: j.limit, featured: !!j.featured, skills: j.skills || [] } }),
    updateJob: (id, d) => rpc('update_job', { p_job: id, p_data: {
      title: d.title, desc: d.desc, reqs: d.reqs, dept: d.dept, specialization: d.specialization,
      type: d.type, city: d.city, exp: d.exp, limit: d.limit, skills: d.skills || [] } }),
    toggleJob: (id) => {
      const j = jobs.find((x) => x.id === id);
      return rpc('set_job_open', { p_job: id, p_open: !j.open });
    },
    raiseLimit: (id, by = 5) => rpc('raise_limit', { p_job: id, p_by: by }),
    deleteJob: (id) => run(supabase.from('jobs').delete().eq('id', id)),
    submitReport: ({ userId, jobId, reason }) => run(supabase.from('reports').insert({
      reporter_id: uid, target_user_id: userId || null, job_id: jobId || null, reason })),

    // ----- account security & search -----
    requestPasswordReset: async (email) => {
      const { error } = await supabase.auth.resetPasswordForEmail(email.trim());
      return error ? fail(error.message) : { ok: true };
    },
    changePassword: async (pw, current) => {
      // re-check the current password first, so a phone left unlocked cannot change it
      const { error: e0 } = await supabase.auth.signInWithPassword({ email: me.email, password: current });
      if (e0) return fail('Your current password is incorrect.');
      const { error } = await supabase.auth.updateUser({ password: pw });
      return error ? fail(error.message) : { ok: true };
    },
    addSearch: ({ dept, city, keyword }) => run(supabase.from('saved_searches').insert({
      user_id: uid, dept: dept || null, city: city || null, keyword: keyword || null })),
    deleteSearch: (id) => run(supabase.from('saved_searches').delete().eq('id', id)),

    // ----- v6: server-side job search (filters + pagination) -----
    fetchJobs: async (f, page = 0) => {
      const clean = cleanTerm;
      let qb = supabase.from('jobs').select('*').eq('published', true)
        .order('created_on', { ascending: false })
        .range(page * PAGE_SIZE, page * PAGE_SIZE + PAGE_SIZE - 1);
      if (f.type && f.type !== 'All') qb = qb.eq('type', f.type);
      if (f.dept && f.dept !== 'All') qb = qb.eq('dept', f.dept);
      if (f.city) qb = qb.ilike('city', `%${clean(f.city)}%`);
      if (f.xpMin != null) qb = qb.gte('exp', f.xpMin);
      if (f.xpMax != null) qb = qb.lte('exp', f.xpMax);
      if (f.cutoff) qb = qb.gte('created_on', f.cutoff);
      if (f.q) {
        const s = clean(f.q);
        qb = qb.or(`title.ilike.*${s}*,company.ilike.*${s}*,city.ilike.*${s}*,specialization.ilike.*${s}*`);
      }
      const { data, error } = await qb;
      return error ? fail(error.message) : { ok: true, jobs: (data || []).map(mapJob) };
    },

    // ----- v6: account recovery with email code, data export, owner stats -----
    resetPassword: async (email, code, pw) => {
      const { error: e1 } = await supabase.auth.verifyOtp({ email: email.trim(), token: code.trim(), type: 'recovery' });
      if (e1) return fail(e1.message);
      const { error: e2 } = await supabase.auth.updateUser({ password: pw });
      return e2 ? fail(e2.message) : { ok: true };
    },
    exportMyData: async () => {
      const { data, error } = await supabase.functions.invoke('export-data', { body: {} });
      return error ? fail(error.message) : { ok: true, data };
    },
    adminCronStatus: async () => {
      const { data, error } = await supabase.rpc('cron_status');
      return error ? fail(error.message) : data;
    },
    fixCron: async () => {
      const { data, error } = await supabase.rpc('schedule_cron_jobs');
      return error ? fail(error.message) : data;
    },
    adminStats: async () => {
      const { data, error } = await supabase.rpc('admin_stats');
      return error ? fail(error.message) : data;
    },

    // ----- v8: directory search on the server, one page at a time -----
    searchPeople: async ({ q, dept, skill, looking, available, relocate }, page = 0) => {
      const { data, error } = await supabase.rpc('search_engineers', {
        p_q: cleanTerm(q) || null, p_dept: dept && dept !== 'All' ? dept : null, p_skill: cleanTerm(skill) || null,
        p_limit: PAGE_SIZE, p_offset: page * PAGE_SIZE,
        p_looking: looking ? true : null, p_available: available || null, p_relocate: relocate ? true : null,
      });
      return error ? fail(error.message) : { ok: true, rows: (data || []).map((p) => mapUser(p, null)) };
    },
    // loads one person (and their experience and portfolio) when a profile or company page opens
    ensureUser: async (id) => {
      if (!id || users.some((u) => u.id === id) || extra.some((u) => u.id === id)) return;
      const [pr, cr, er, pf] = await Promise.all([
        supabase.from('profiles').select(PROFILE_COLS).eq('id', id).maybeSingle(),
        supabase.from('contacts').select('*').eq('user_id', id).maybeSingle(),
        supabase.from('experiences').select('*').eq('user_id', id),
        supabase.from('portfolio_items').select('*').eq('user_id', id),
      ]);
      if (pr.data) setExtra((prev) => [...prev, mapUser(pr.data, cr.data)]);
      if (er.data) setExperiences((prev) => [...prev, ...er.data.filter((x) => !prev.some((y) => y.id === x.id)).map(mapExp)]);
      if (pf.data) setPortfolio((prev) => [...prev, ...pf.data.filter((x) => !prev.some((y) => y.id === x.id)).map(mapPortfolio)]);
    },

    // ----- admin -----
    reviewJob: async (id, ok, reason) => {
      const r = await rpc('review_job', { p_job: id, p_ok: ok, p_reason: reason || null });
      if (r.ok && r.queued > 0) await drainMatches();
      return r;
    },
    adminDecide: (id, ok) => api.setVerification(id, ok ? 'Verified' : 'Rejected'),
    setVerification: async (id, status) => {
      const r = await run(supabase.from('profiles').update({ verified: status }).eq('id', id));
      if (r.ok && status === 'Verified') supabase.functions.invoke('purge-verification', { body: {} }).then(() => {}, () => {});
      return r;
    },
    setSuspended: (userId, v) => run(supabase.from('profiles').update({ suspended: v }).eq('id', userId)),
    resolveReport: (id) => run(supabase.from('reports').update({ status: 'resolved' }).eq('id', id)),
    reviewFeatured: async (id, ok) => {
      const r = await rpc('review_featured', { p_id: id, p_ok: ok });
      if (r.ok && r.queued > 0) await drainMatches();
      return r;
    },
    // CV path for someone else's CV: the server decides whether this viewer may have it
    cvAccess: async (userId) => {
      const { data, error } = await supabase.rpc('get_cv_access', { p_user: userId });
      return error || !data?.ok ? { ok: false } : data;
    },
    updateSetting: (key, value) => run(supabase.from('app_settings').update({ value }).eq('key', key)),
    saveAd: (ad) => ad.id
      ? run(supabase.from('ads').update({ title: ad.title, body: ad.body, link: ad.link || null }).eq('id', ad.id))
      : run(supabase.from('ads').insert({ title: ad.title, body: ad.body, link: ad.link || null, active: true })),
    toggleAd: (ad) => run(supabase.from('ads').update({ active: !ad.active }).eq('id', ad.id)),
    deleteAd: (id) => run(supabase.from('ads').delete().eq('id', id)),
    assignPackage: (hrId, pkg, months) => {
      const ends = new Date(Date.now() + months * 30 * 864e5).toISOString().slice(0, 10);
      return run(supabase.from('subscriptions').insert({
        hr_id: hrId, package_name: pkg.name, jobs_limit: pkg.jobs, cvs_limit: pkg.cvs, ends_on: ends }));
    },
  };
  return <Ctx.Provider value={api}>{children}</Ctx.Provider>;
}
