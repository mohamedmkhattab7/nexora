import React, { useState, useEffect } from 'react';
import { View, Alert, Switch, Linking, TouchableOpacity, Image, FlatList, Share, Modal, Pressable } from 'react-native';
import * as DocumentPicker from 'expo-document-picker';
import * as ImagePicker from 'expo-image-picker';
import { Ionicons } from '@expo/vector-icons';
import { Screen, Txt, Btn, Card, Chip, Chips, Field, Row, Avatar, SearchBar, HScroll, Verified, Tabs, Bell, Header, ImageBackground, deptArt, EmptyState, LoadError, timeAgo, Banner, fmtDate, isExpired } from '../ui';
import { useTheme } from '../theme';
import { PUBLIC_SITE_URL } from '../config';
import { useApp, DEPTS, TYPES, PAGE_SIZE, availableLabel } from '../store';
import { ExperienceList, PortfolioList } from './Career';
import { VerificationCard } from './Settings';

// how many of the engineer's skills match the job's required skills
const matchScore = (j, me) => (j.requiredSkills || []).filter((s) => (me.skills || []).includes(s)).length;
// profile completeness, out of 100
const completeness = (u, exp, port) => {
  const checks = [!!u.name, !!u.avatarUrl, !!u.title, !!u.city, !!u.dept, !!u.summary, (u.skills || []).length >= 3,
    u.hasCv, exp.some((x) => x.userId === u.id), !!u.phone, port.some((x) => x.userId === u.id)];
  return Math.round((checks.filter(Boolean).length / checks.length) * 100);
};
const askReport = (submit) => Alert.alert('Report', 'Why are you reporting this?', [
  { text: 'Fake or spam', onPress: () => submit('Fake or spam') },
  { text: 'Wrong information', onPress: () => submit('Wrong information') },
  { text: 'Other', onPress: () => submit('Other') },
  { text: 'Cancel', style: 'cancel' },
]);
// darker shades on light backgrounds so the status text is readable
const statusColor = (s, t) => {
  const L = !t.dark;
  return ({ Accepted: L ? '#15803d' : t.ok, Shortlisted: L ? '#15803d' : t.ok, Rejected: L ? '#b91c1c' : t.err,
    Withdrawn: t.mut, Interview: L ? '#7e22ce' : '#a855f7', Viewed: L ? '#1d4ed8' : t.blue }[s] || t.chipx);
};
const Badge = ({ s }) => { const { t } = useTheme(); return <Chip label={s} color={statusColor(s, t)} />; };
const viewCv = async (cvAccess, fileUrl, u) => {
  const r = await cvAccess(u.id);               // the server checks that this viewer may open the CV
  const url = r.ok && r.path ? await fileUrl('cvs', r.path) : null;
  if (url) Linking.openURL(url); else Alert.alert('CV', 'This CV is not available to you.');
};
const waNumber = (p) => { const d = (p || '').replace(/\D/g, ''); return d.startsWith('0') ? '20' + d.slice(1) : d; };
const ago = timeAgo;
// why an engineer cannot apply yet (null = can apply). The server enforces this too.
const applyBlock = (me) => (me.verified === 'Verified' ? null
  : me.verified === 'Pending Review' ? 'Your verification is under review.' : 'Verify your account to apply.');
const APPLY_WHY = 'Until you are verified you can browse jobs, build your profile and save jobs, but you cannot apply or appear to companies.';
// badges that make a search result worth opening: looking now, when they can start, open to relocation
const SearchBadges = ({ u }) => (u.looking || u.availableIn || u.relocate) ? (
  <Row style={{ flexWrap: 'wrap', marginTop: 6 }}>
    {u.looking && <Chip label="بادوّر دلوقتي" on />}
    {!!u.availableIn && <Chip label={availableLabel(u.availableIn)} />}
    {u.relocate && <Chip label="بيقبل النقل" />}
  </Row>) : null;

export function JobCard({ job, nav }) {
  const { t } = useTheme();
  const { me, apps, apply } = useApp();
  const applied = apps.some((a) => a.jobId === job.id && a.userId === me.id && a.status !== 'Withdrawn');
  const doApply = () => Alert.alert('Apply to this job?',
    `${job.title}\nYour CV "${me.cv || 'on file'}" will be sent to ${job.company || 'the company'}.`,
    [{ text: 'Cancel', style: 'cancel' }, { text: 'Apply', onPress: async () => {
      const r = await apply(job.id); Alert.alert(r.ok ? 'Application sent' : 'Cannot apply', r.msg);
    } }]);
  const closed = !job.open || isExpired(job);
  const block = me.role === 'engineer' ? applyBlock(me) : null;
  const btn = me.role !== 'engineer' ? null
    : applied ? <Btn small outline title="Applied ✔" />
    : closed ? <Btn small outline title="Closed" />
    : block ? <Btn small outline title={me.verified === 'Pending Review' ? 'Under review' : 'Verify to apply'} onPress={() => nav.navigate('Verify')} />
    : <Btn small title="Apply" onPress={doApply} />;
  const open = () => nav.navigate('JobDetail', { id: job.id });
  const meta = `${job.city || '—'} · ${job.exp}+ yrs${closed ? ' · Closed' : ''}`;
  if (job.featured) return (
    <TouchableOpacity activeOpacity={0.9} onPress={open} style={{ marginBottom: 10 }}>
      <ImageBackground source={deptArt(job.dept)} imageStyle={{ borderRadius: 16 }} style={{ height: 160, borderRadius: 16, overflow: 'hidden', borderWidth: 1, borderColor: t.y }}>
        <View style={{ flex: 1, backgroundColor: 'rgba(8,11,20,0.6)', padding: 12, justifyContent: 'space-between' }}>
          <View style={{ flexDirection: 'row' }}><Chip label="FEATURED" on /></View>
          <Row style={{ justifyContent: 'space-between', alignItems: 'flex-end' }}>
            <View style={{ flex: 1, paddingRight: 8 }}>
              <Txt b s={17} style={{ color: '#fff' }}>{job.title}</Txt>
              <Txt s={13} style={{ color: '#d6dbea' }}>{job.company}</Txt>
              <Txt s={13} style={{ color: '#aab3cc', marginTop: 2 }}>{meta}</Txt>
            </View>
            {btn}
          </Row>
        </View>
      </ImageBackground>
    </TouchableOpacity>
  );
  return (
    <Card onPress={open}>
      <Row style={{ alignItems: 'flex-start' }}>
        <Image source={deptArt(job.dept)} style={{ width: 74, height: 74, borderRadius: 12, marginRight: 12 }} />
        <View style={{ flex: 1 }}>
          <Txt b s={15} numberOfLines={2}>{job.title}</Txt>
          <Txt m numberOfLines={1}>{job.company}</Txt>
          <Txt m s={13} style={{ marginTop: 3 }}>{meta}</Txt>
          <Txt m s={13}>{job.type}</Txt>
        </View>
      </Row>
      {btn && <View style={{ alignItems: 'flex-end', marginTop: 8 }}>{btn}</View>}
    </Card>
  );
}

const Sponsored = ({ ad }) => (
  <Card onPress={ad.link ? () => Linking.openURL(ad.link) : undefined}>
    <Chip label="Sponsored" /><Txt b>{ad.title}</Txt><Txt m s={13}>{ad.body}</Txt>
  </Card>
);

export function Home({ navigation }) {
  const { me, jobs, apps, jobOf, notes, userOf, activeCount, ads, settings, unread, loadError, reload } = useApp();
  const { t } = useTheme();
  const errBanner = <LoadError />;
  const head = (
    <Row style={{ justifyContent: 'space-between', marginBottom: 14, marginTop: 28 }}>
      <Row><Avatar name={me.name} uri={me.avatarUrl} size={46} /><View><Txt m>Welcome back,</Txt><Txt b s={20}>{me.name}</Txt></View></Row>
      <Bell onPress={() => navigation.navigate('Notifications')} dot={unread > 0} />
    </Row>
  );
  if (me.role === 'hr') {
    const mine = jobs.filter((j) => j.hrId === me.id);
    const recent = apps.filter((a) => mine.some((j) => j.id === a.jobId)).slice(-5).reverse();
    return (
      <Screen>{head}{errBanner}
        <Row style={{ marginBottom: 8 }}>
          <Card style={{ flex: 1, marginRight: 8 }}><Ionicons name="briefcase" size={22} color={t.blue} /><Txt b s={26}>{mine.length}</Txt><Txt m>Jobs posted</Txt></Card>
          <Card style={{ flex: 1 }}><Ionicons name="people" size={22} color={t.y} /><Txt b s={26}>{mine.reduce((s, j) => s + activeCount(j.id), 0)}</Txt><Txt m>Applicants</Txt></Card>
        </Row>
        <Btn title="Post a Job" onPress={() => navigation.navigate('PostJob')} />
        <Btn title="Manage My Jobs" outline onPress={() => navigation.navigate('MyJobs')} />
        <Txt b s={16} style={{ marginTop: 18, marginBottom: 8 }}>Latest applicants</Txt>
        {recent.length === 0 && <Txt m>No applicants yet.</Txt>}
        {recent.map((a) => <Card key={a.id} onPress={() => navigation.navigate('Applicants', { id: a.jobId })}><Txt b>{userOf(a.userId)?.name}</Txt><Txt m s={13}>{jobOf(a.jobId)?.title} · {a.date}</Txt></Card>)}
      </Screen>
    );
  }
  const open = jobs.filter((j) => j.open);
  const match = open.filter((j) => !j.featured && (matchScore(j, me) > 0 || (j.dept === me.dept && !(j.requiredSkills || []).length)))
    .sort((a, b) => matchScore(b, me) - matchScore(a, me));
  const feat = open.filter((j) => j.featured);
  const rest = open.filter((j) => !j.featured && j.dept !== me.dept).slice(0, 5);
  const mineApps = apps.filter((a) => a.userId === me.id);
  const Sec = ({ title, data }) => data.length ? <><Txt b s={16} style={{ marginTop: 10, marginBottom: 8 }}>{title}</Txt>{data.map((j) => <JobCard key={j.id} job={j} nav={navigation} />)}</> : null;
  return (
    <Screen>{head}{errBanner}
      {me.role === 'engineer' && me.verified !== 'Verified' && <Banner icon="shield-checkmark-outline"
        title={me.verified === 'Pending Review' ? 'Your verification is under review' : me.verified === 'Not Submitted' ? 'Verify your account' : 'Please send your document again'}
        body={APPLY_WHY}
        action={me.verified === 'Pending Review' ? undefined : 'Verify now'} onAction={() => navigation.navigate('Verify')} />}
      {settings.ads_enabled && ads.slice(0, 1).map((ad) => <Sponsored key={ad.id} ad={ad} />)}
      <Sec title="Featured jobs" data={feat} />
      <Sec title="Matched to your skills" data={match} />
      <Sec title="New jobs" data={rest} />
      {mineApps.length > 0 && <><Txt b s={16} style={{ marginTop: 10, marginBottom: 8 }}>Application updates</Txt>
        {mineApps.slice(-3).map((a) => <Card key={a.id}><Row style={{ justifyContent: 'space-between' }}><Txt b style={{ flex: 1 }}>{jobOf(a.jobId)?.title}</Txt><Badge s={a.status} /></Row></Card>)}</>}
    </Screen>
  );
}

export function People({ navigation }) {
  const { me, searchPeople } = useApp();
  const [q, setQ] = useState(''); const [d, setD] = useState('All'); const [skill, setSkill] = useState('');
  const [looking, setLooking] = useState(false); const [now, setNow] = useState(false); const [reloc, setReloc] = useState(false);
  const [rows, setRows] = useState([]); const [pg, setPg] = useState(0); const [more, setMore] = useState(false); const [busy, setBusy] = useState(false);
  const runSearch = async (p) => {
    setBusy(true);
    const r = await searchPeople({ q, dept: d, skill, looking, available: now ? 'now' : null, relocate: reloc }, p);
    setBusy(false);
    if (!r.ok) return Alert.alert('Search failed', r.msg);
    setRows((prev) => (p === 0 ? r.rows : [...prev, ...r.rows]));
    setPg(p); setMore(r.rows.length === PAGE_SIZE);
  };
  useEffect(() => { const h = setTimeout(() => runSearch(0), 350); return () => clearTimeout(h); }, [q, d, skill, looking, now, reloc]);
  return (
    <Screen scroll={false}>
      <Header title="Engineers Directory" />
      {me.role === 'hr' && me.verified !== 'Verified' && <Banner icon="lock-closed-outline" title="Your company must be verified" body="Verified companies can browse engineers. Engineers can always see each other." />}
      <SearchBar value={q} onChangeText={setQ} placeholder="Search name, skill, company, city..." />
      <HScroll>{['All', ...DEPTS].map((x) => <Chip key={x} label={x} on={d === x} onPress={() => setD(x)} />)}</HScroll>
      <HScroll>
        <Chip label="بادوّر" on={looking} onPress={() => setLooking(!looking)} />
        <Chip label="متاح فوراً" on={now} onPress={() => setNow(!now)} />
        <Chip label="بيقبل النقل" on={reloc} onPress={() => setReloc(!reloc)} />
      </HScroll>
      <SearchBar value={skill} onChangeText={setSkill} placeholder="Filter by skill (AutoCAD, PLC, Revit...)" />
      <FlatList2 data={rows} onMore={() => more && !busy && runSearch(pg + 1)} render={(u) => (
        <Card onPress={() => navigation.navigate('EngineerProfile', { id: u.id })}>
          <Row><Avatar name={u.name} uri={u.avatarUrl} size={48} /><View style={{ flex: 1 }}>
            <Row><Txt b numberOfLines={1} style={{ flexShrink: 1 }}>{u.name} </Txt><Verified on={u.verified === 'Verified'} /></Row>
            <Txt m s={13} numberOfLines={1}>{u.title}{u.currentCompany ? ' · ' + u.currentCompany : ''}</Txt>
            <Txt m s={13} numberOfLines={1}>{u.dept}{u.specialization ? ' · ' + u.specialization : ''}</Txt>
            <Txt m s={13} numberOfLines={1}>{u.exp} Yrs Exp · {u.city}</Txt></View></Row>
          <SearchBadges u={u} />
        </Card>)} />
    </Screen>
  );
}
function FlatList2({ data, render, onMore }) {
  return <FlatList data={data} keyExtractor={(x) => x.id} renderItem={({ item }) => render(item)} initialNumToRender={10} windowSize={5} onEndReached={onMore} onEndReachedThreshold={0.4} ListEmptyComponent={<EmptyState icon="people-outline" title="No engineers found" body="Try another search or department." />} />;
}

function ProfileBody({ u, mine, navigation, cvOpen }) {
  const { me, fileUrl, cvAccess, uploadCv } = useApp();
  const { t } = useTheme();
  const [tab, setTab] = useState('About');
  const tabs = ['About', 'Skills', 'Portfolio', 'CV'];
  const viewer = useApp().me;
  const canCv = !!u.hasCv && (mine || !!cvOpen);
  const pickCv = async () => {
    const r = await DocumentPicker.getDocumentAsync({ type: ['application/pdf', 'application/msword', 'application/vnd.openxmlformats-officedocument.wordprocessingml.document'] });
    if (r.canceled) return;
    const x = await uploadCv(r.assets[0]);
    Alert.alert(x.ok ? 'Done' : 'Upload failed', x.ok ? 'CV uploaded.' : x.msg);
  };
  return (<>
    <Tabs items={tabs} value={tab} onChange={setTab} />
    {tab === 'About' && <>
      <Txt b s={16}>Professional Summary</Txt><Txt m style={{ marginTop: 4 }}>{u.summary || '—'}</Txt>
      <Txt b s={16} style={{ marginTop: 14 }}>Department</Txt><Txt m>{u.dept}{u.specialization ? ' · ' + u.specialization : ''}</Txt>
      {!!u.university && <Txt m s={13}>{u.university}{u.gradYear ? ' · Class of ' + u.gradYear : ''}</Txt>}
      <ExperienceList userId={u.id} />
      {mine && <Btn title="Edit experience & education" outline onPress={() => navigation.navigate('MyExperience')} />}
    </>}
    {tab === 'Skills' && <>
      <Chips>{(u.skills || []).map((s) => <Chip key={s} label={u.skillLevels?.[s] ? `${s} · ${u.skillLevels[s]}` : s} />)}</Chips>
      {!(u.skills || []).length && <Txt m>No skills added yet.</Txt>}
      {mine && <Btn title="Edit skills" outline onPress={() => navigation.navigate('EditProfile')} />}
    </>}
    {tab === 'Portfolio' && <>
      <PortfolioList userId={u.id} />
      {mine && <Btn title="Manage portfolio" outline onPress={() => navigation.navigate('MyPortfolio')} />}
    </>}
    {tab === 'CV' && <Card>
      <Row><Ionicons name="document-text" size={28} color={t.y} style={{ marginRight: 10 }} /><View style={{ flex: 1 }}><Txt b>{u.cv || (u.hasCv ? 'CV on file' : 'No CV uploaded')}</Txt>
        <Txt m s={13}>{mine ? 'Sent when you apply, and to companies whose request you accept.' : 'Shared with a company only after you agree.'}</Txt></View></Row>
      {canCv && <Btn title="View CV" onPress={() => viewCv(cvAccess, fileUrl, u)} />}
      {!canCv && u.hasCv && !mine && <Txt m s={13} style={{ marginTop: 8 }}>{viewer?.role === 'hr' ? 'The CV opens after this engineer accepts your contact request, or when they apply to your job.' : 'This CV is private.'}</Txt>}
      {mine && <Btn title={u.hasCv ? 'Replace CV' : 'Upload CV'} outline onPress={pickCv} />}
    </Card>}
  </>);
}

// A company asks; the engineer answers. Phone, email and CV appear only after "accepted".
function ContactRequestModal({ visible, onClose, engineer }) {
  const { t } = useTheme();
  const { me, jobs, myCompany, requestContact } = useApp();
  const [msg, setMsg] = useState(''); const [jobId, setJobId] = useState(null); const [busy, setBusy] = useState(false);
  const mineOpen = jobs.filter((j) => j.hrId === me.id && j.published && j.open && !isExpired(j));
  const send = async () => {
    setBusy(true);
    const r = await requestContact(engineer.id, jobId, msg.trim());
    setBusy(false);
    Alert.alert(r.ok ? 'Sent' : 'Cannot send', r.msg);
    if (r.ok) { setMsg(''); setJobId(null); onClose(); }
  };
  return (
    <Modal transparent visible={visible} animationType="slide" onRequestClose={onClose}>
      <Pressable style={{ flex: 1, backgroundColor: 'rgba(0,0,0,0.5)', justifyContent: 'flex-end' }} onPress={onClose}>
        <Pressable style={{ backgroundColor: t.card, padding: 16, borderTopLeftRadius: 16, borderTopRightRadius: 16 }} onPress={() => {}}>
          <Txt b s={17}>طلب تواصل مع {engineer.name}</Txt>
          <Txt m s={13} style={{ marginTop: 4, marginBottom: 10 }}>A contact credit is reserved until {engineer.name} answers. A declined or expired request returns it.{myCompany ? ` Your credits: ${myCompany.credits}.` : ''}</Txt>
          {mineOpen.length > 0 && <>
            <Txt m s={13} style={{ marginBottom: 6 }}>About which job? (optional)</Txt>
            <Chips>{mineOpen.map((j) => <Chip key={j.id} label={j.title} on={jobId === j.id} onPress={() => setJobId(jobId === j.id ? null : j.id)} />)}</Chips>
          </>}
          <Field label="Message" helper="Optional. Keep it short: who you are and what the role is." placeholder="Message" multiline value={msg} onChangeText={setMsg} />
          <Btn title={busy ? 'Please wait...' : 'Send request'} onPress={busy ? undefined : send} />
          <Btn outline title="Cancel" onPress={onClose} />
        </Pressable>
      </Pressable>
    </Modal>
  );
}

export function EngineerProfile({ route, navigation }) {
  const { userOf, me, submitReport, ensureUser, contactReqs, apps, logProfileView } = useApp();
  const { t } = useTheme();
  const id = route.params.id;
  const [ask, setAsk] = useState(false);
  useEffect(() => { ensureUser(id); }, [id]);
  useEffect(() => { if (me.role === 'hr' && id !== me.id) logProfileView(id); }, [id]);
  const u = userOf(id);
  if (!u) return <Screen><EmptyState icon="person-outline" title="Profile not found" /></Screen>;
  const isHr = me.role === 'hr';
  const reqs = isHr ? contactReqs.filter((r) => r.engineer_id === u.id) : [];
  const accepted = reqs.find((r) => r.status === 'accepted');
  const pending = reqs.find((r) => r.status === 'pending');
  // the CV opens only after an accepted request, or when this engineer applied to one of the company's jobs
  const cvOpen = isHr && (!!accepted || apps.some((a) => a.userId === u.id && a.status !== 'Withdrawn'));
  return (
    <Screen>
      <View style={{ alignItems: 'center', marginBottom: 12 }}>
        <Avatar name={u.name} uri={u.avatarUrl} size={92} />
        <Row style={{ marginTop: 8 }}><Txt b s={21}>{u.name} </Txt><Verified on={u.verified === 'Verified'} size={19} /></Row>
        <Txt m>{u.title}{u.exp ? ` · ${u.exp} Yrs Exp` : ''}</Txt>
        <Txt m s={13}><Ionicons name="location-outline" size={12} color={t.mut} /> {u.city || '—'}, Egypt</Txt>
        <SearchBadges u={u} />
      </View>
      {isHr && me.id !== u.id && (accepted ? (
        <Card>
          <Txt b>Contact details</Txt>
          {!!accepted.phone && <Txt style={{ marginTop: 4 }}>{accepted.phone}</Txt>}
          {!!accepted.email && <Txt m s={13}>{accepted.email}</Txt>}
          <Row>
            {!!accepted.phone && <Btn title="Call" outline onPress={() => Linking.openURL('tel:' + accepted.phone)} style={{ flex: 1 }} />}
            {!!accepted.phone && <Btn title="WhatsApp" outline onPress={() => Linking.openURL('https://wa.me/' + waNumber(accepted.phone))} style={{ flex: 1, marginLeft: 6 }} />}
            {!!accepted.email && <Btn title="Email" outline onPress={() => Linking.openURL('mailto:' + accepted.email)} style={{ flex: 1, marginLeft: 6 }} />}
          </Row>
        </Card>
      ) : pending ? <Btn outline disabled title="Request sent · waiting for the answer" icon="time-outline" />
        : me.verified !== 'Verified' ? <Banner icon="lock-closed-outline" title="Your company must be verified" body="Verified companies can ask engineers to share their contact details." />
        : <Btn title="طلب تواصل" icon="mail-outline" onPress={() => setAsk(true)} />)}
      <ProfileBody u={u} mine={me.id === u.id} navigation={navigation} cvOpen={cvOpen} />
      {me.id !== u.id && <Btn title="Report profile" outline onPress={() => askReport(async (reason) => {
        const r = await submitReport({ userId: u.id, reason });
        Alert.alert(r.ok ? 'Thanks' : 'Failed', r.ok ? 'The team will review it.' : r.msg);
      })} />}
      {isHr && <ContactRequestModal visible={ask} onClose={() => setAsk(false)} engineer={u} />}
    </Screen>
  );
}

export function Jobs({ navigation }) {
  const { notes, ads, settings, me, addSearch, fetchJobs, unread } = useApp();
  const [q, setQ] = useState(''); const [ty, setTy] = useState('All'); const [d, setD] = useState('All');
  const [city, setCity] = useState(''); const [xp, setXp] = useState('Any'); const [when, setWhen] = useState('Any');
  const [more, setMore] = useState(false);
  const [list, setList] = useState([]); const [page, setPage] = useState(0);
  const [hasMore, setHasMore] = useState(false); const [loading, setLoading] = useState(false);
  const XP = { Any: [null, null], '0-2': [0, 2], '3-5': [3, 5], '6+': [6, null] };
  const DAYS = { Any: 0, '7 days': 7, '30 days': 30 };
  // server-side search: filters run in Supabase, results come in pages of PAGE_SIZE
  const load = async (p) => {
    setLoading(true);
    const cutoff = DAYS[when] ? new Date(Date.now() - DAYS[when] * 864e5).toISOString().slice(0, 10) : null;
    const r = await fetchJobs({ q: q.trim(), type: ty, dept: d, city: city.trim(), xpMin: XP[xp][0], xpMax: XP[xp][1], cutoff }, p);
    setLoading(false);
    if (!r.ok) return Alert.alert('Search failed', r.msg);
    setList((prev) => (p === 0 ? r.jobs : [...prev, ...r.jobs]));
    setPage(p);
    setHasMore(r.jobs.length === PAGE_SIZE);
  };
  useEffect(() => { const h = setTimeout(() => load(0), 350); return () => clearTimeout(h); }, [q, ty, d, city, xp, when]);
  const shown = list.slice().sort((a, b) => (b.featured ? 1 : 0) - (a.featured ? 1 : 0) || matchScore(b, me) - matchScore(a, me));
  return (
    <Screen scroll={false}>
      <Header title="Jobs" right={<Bell onPress={() => navigation.navigate('Notifications')} dot={unread > 0} />} />
      <LoadError />
      <SearchBar value={q} onChangeText={setQ} placeholder="Search jobs, company, skill..." />
      <HScroll>
        {['All', ...TYPES].map((x) => <Chip key={x} label={x} on={ty === x} onPress={() => setTy(x)} />)}
        <Chip label={more ? 'Less filters ▲' : 'More filters ▼'} onPress={() => setMore(!more)} />
      </HScroll>
      {more && <View style={{ marginBottom: 6 }}>
        <Field placeholder="Governorate / city" value={city} onChangeText={setCity} />
        <HScroll>{['All', ...DEPTS].map((x) => <Chip key={x} label={x} on={d === x} onPress={() => setD(x)} />)}</HScroll>
        <HScroll>{Object.keys(XP).map((x) => <Chip key={x} label={x === 'Any' ? 'Any experience' : x + ' yrs'} on={xp === x} onPress={() => setXp(x)} />)}</HScroll>
        <HScroll>{Object.keys(DAYS).map((x) => <Chip key={x} label={x === 'Any' ? 'Any date' : 'Last ' + x} on={when === x} onPress={() => setWhen(x)} />)}</HScroll>
      </View>}
      {me.role === 'engineer' && <Btn title="Save this search" outline small style={{ marginBottom: 6 }} onPress={async () => {
        const r = await addSearch({ dept: d === 'All' ? null : d, city: city.trim(), keyword: q.trim() });
        Alert.alert(r.ok ? 'Saved' : 'Failed', r.ok ? 'We will notify you when a matching job is approved.' : r.msg);
      }} />}
      <FlatList data={shown} keyExtractor={(j) => j.id}
        ListHeaderComponent={settings.ads_enabled && ads[0] ? <Sponsored ad={ads[0]} /> : null}
        ListEmptyComponent={<EmptyState icon="briefcase-outline" title={loading ? 'Loading...' : 'No jobs match your filters'} body={loading ? '' : 'Try removing a filter.'} />}
        ListFooterComponent={hasMore ? <Btn title={loading ? 'Loading...' : 'Load more'} outline onPress={() => !loading && load(page + 1)} /> : null}
        renderItem={({ item }) => <JobCard job={item} nav={navigation} />} />
    </Screen>
  );
}

export function JobDetail({ route, navigation }) {
  const { jobOf, apply, me, apps, activeCount, submitReport, saved, toggleSave, userOf, logJobView } = useApp();
  const { t } = useTheme();
  const j = jobOf(route.params.id);
  useEffect(() => { if (j && me.id !== j.hrId) logJobView(j.id); }, [j?.id]);
  if (!j) return <Screen><EmptyState icon="alert-circle-outline" title="This job is not available" body="It may have been closed or removed." /></Screen>;
  const hr = userOf(j.hrId);
  const applied = apps.some((a) => a.jobId === j.id && a.userId === me.id && a.status !== 'Withdrawn');
  const closed = !j.open || isExpired(j);
  const block = me.role === 'engineer' ? applyBlock(me) : null;
  const isSaved = saved.includes(j.id);
  const go = () => Alert.alert('Apply to this job?',
    `${j.title}\nYour CV "${me.cv || 'on file'}" will be sent to ${j.company || 'the company'}.`,
    [{ text: 'Cancel', style: 'cancel' }, { text: 'Apply', onPress: async () => {
      const r = await apply(j.id); Alert.alert(r.ok ? 'Application sent' : 'Cannot apply', r.msg);
    } }]);
  const Meta = ({ icon, text }) => <Row style={{ marginRight: 16, marginTop: 6 }}><Ionicons name={icon} size={15} color={t.mut} /><Txt m s={13} style={{ marginLeft: 4 }}>{text}</Txt></Row>;
  return (
    <Screen pad={0}>
      <ImageBackground source={deptArt(j.dept)} style={{ height: 170, justifyContent: 'flex-end', padding: 12 }}>
        {j.featured && <View style={{ position: 'absolute', right: 12, bottom: 12 }}><Chip label="Featured" on /></View>}
      </ImageBackground>
      <View style={{ padding: 16 }}>
        <Txt b s={22}>{j.title}</Txt>
        <Row style={{ marginTop: 2 }}><Txt onPress={() => navigation.navigate('CompanyPage', { id: j.hrId })}>{j.company} </Txt><Verified on={hr?.verified === 'Verified'} /></Row>
        <Row style={{ flexWrap: 'wrap' }}><Meta icon="location-outline" text={j.city || '—'} /><Meta icon="time-outline" text={j.type} /><Meta icon="ribbon-outline" text={`${j.exp}+ Years`} /></Row>
        <Txt m s={13} style={{ marginTop: 8 }}>{j.dept}{j.specialization ? ' · ' + j.specialization : ''} · Applicants: {activeCount(j.id)}{j.limit ? ' / ' + j.limit : ''} · {closed ? 'Closed' : 'Open'}{j.expiresOn && !closed ? ' · until ' + fmtDate(j.expiresOn) : ''}</Txt>
        <Txt b s={16} style={{ marginTop: 16 }}>Job Description</Txt><Txt m style={{ marginTop: 4 }}>{j.desc}</Txt>
        <Txt b s={16} style={{ marginTop: 16 }}>Requirements</Txt><Txt m style={{ marginTop: 4 }}>{j.reqs}</Txt>
        {me.role === 'engineer' && (applied ? <Btn title="Applied ✔" outline />
          : closed ? <Btn title="Closed" outline />
          : block ? <>
            <Btn title="Apply Now" disabled />
            <Banner icon="lock-closed-outline" title={block} body={APPLY_WHY}
              action={me.verified === 'Pending Review' ? undefined : 'Verify now'} onAction={() => navigation.navigate('Verify')} />
          </> : <Btn title="Apply Now" onPress={go} />)}
        <Btn title="Share job" outline icon="share-social-outline" onPress={() => Share.share({ message: `${j.title} · ${j.company || ''} · ${j.city || ''}\nشوف الوظيفة دي على NEXORA${PUBLIC_SITE_URL ? '\n' + PUBLIC_SITE_URL + '/jobs/job.html?id=' + j.id : ''}` })} />
        {me.role !== 'admin' && <Btn title={isSaved ? 'Saved' : 'Save Job'} icon={isSaved ? 'bookmark' : 'bookmark-outline'} outline onPress={() => toggleSave(j.id)} />}
        {me.role === 'engineer' && <Btn title="Report job" outline onPress={() => askReport(async (reason) => {
          const r = await submitReport({ jobId: j.id, reason });
          Alert.alert(r.ok ? 'Thanks' : 'Failed', r.ok ? 'The team will review it.' : r.msg);
        })} />}
        {me.id === j.hrId && <Btn title="View Applicants" onPress={() => navigation.navigate('Applicants', { id: j.id })} />}
      </View>
    </Screen>
  );
}

export function SavedJobs({ navigation }) {
  const { jobs, saved } = useApp();
  const list = jobs.filter((j) => saved.includes(j.id));
  return <Screen>{list.length === 0 && <Txt m>No saved jobs yet.</Txt>}{list.map((j) => <JobCard key={j.id} job={j} nav={navigation} />)}</Screen>;
}

export function MyApplications() {
  const { apps, me, jobOf, withdraw, history } = useApp();
  const { t } = useTheme();
  const [tab, setTab] = useState('All');
  const closed = ['Accepted', 'Rejected', 'Withdrawn'];
  const list = apps.filter((a) => a.userId === me.id && jobOf(a.jobId) && (tab === 'All' || (tab === 'Closed') === closed.includes(a.status)));
  return (
    <Screen>
      <Tabs items={['All', 'Active', 'Closed']} value={tab} onChange={setTab} />
      {list.length === 0 && <EmptyState icon="document-text-outline" title="No applications yet" body="Apply to a job from the Jobs tab." />}
      {list.map((a, i) => {
        const j = jobOf(a.jobId);
        const steps = history.filter((h) => h.appId === a.id).map((h) => h.status);
        return (
          <View key={a.id} style={{ flexDirection: 'row' }}>
            <View style={{ width: 26, alignItems: 'center' }}>
              <View style={{ width: 12, height: 12, borderRadius: 6, backgroundColor: statusColor(a.status, t), marginTop: 20 }} />
              {i < list.length - 1 && <View style={{ flex: 1, width: 2, backgroundColor: t.bd }} />}
            </View>
            <Card style={{ flex: 1 }}>
              <Row><Image source={deptArt(j.dept)} style={{ width: 44, height: 44, borderRadius: 10, marginRight: 10 }} />
                <View style={{ flex: 1 }}><Txt b>{j.title}</Txt><Txt m s={13}>{j.company}</Txt></View><Badge s={a.status} /></Row>
              <Txt m s={13} style={{ marginTop: 6 }}>Applied {ago(a.date)}</Txt>
              {steps.length > 1 && <Txt m s={13} style={{ marginTop: 4 }}>{steps.join(' → ')}</Txt>}
              {!closed.includes(a.status) && <Btn title="Withdraw" outline small style={{ marginTop: 8, alignSelf: 'flex-start' }} onPress={() => withdraw(a.id)} />}
            </Card>
          </View>);
      })}
    </Screen>
  );
}

export function Notifications() {
  const { notes, markAllRead, unread } = useApp();
  return <Screen>
    {unread > 0 && <Btn title={`Mark all as read (${unread})`} outline onPress={markAllRead} />}
    {notes.length === 0 && <EmptyState icon="notifications-outline" title="No notifications yet" body="Updates about your applications and jobs appear here." />}
    {notes.map((n) => <Card key={n.id}><Txt>{n.text}</Txt><Txt m s={13}>{ago(n.date)}</Txt></Card>)}</Screen>;
}

function SettingsPanel({ navigation }) {
  const { me, membership, setPushEnabled, logout } = useApp();
  const { t, toggle } = useTheme();
  const Line = ({ label, children }) => <Row style={{ justifyContent: 'space-between', paddingVertical: 8 }}><Txt>{label}</Txt>{children}</Row>;
  const Go = ({ label, to }) => <Btn title={label} outline onPress={() => navigation.navigate(to)} />;
  return (<>
    <VerificationCard />
    <Card>
      <Line label="Push notifications"><Switch value={!!me.pushEnabled} onValueChange={(v) => setPushEnabled(v)} trackColor={{ true: t.y }} /></Line>
      <Line label="Dark mode"><Switch value={t.dark} onValueChange={toggle} trackColor={{ true: t.y }} /></Line>
      <Line label="Notifications"><TouchableOpacity onPress={() => navigation.navigate('Notifications')}><Ionicons name="chevron-forward" size={20} color={t.mut} /></TouchableOpacity></Line></Card>
    {me.role === 'engineer' && <Go label="My Applications" to="MyApplications" />}
    {me.role === 'engineer' && <Go label="Contact requests" to="ContactRequests" />}
    {me.role === 'engineer' && me.verified === 'Verified' && <Go label="Post a job for my team" to="TeamPost" />}
    {me.role !== 'admin' && <Go label="Saved jobs" to="SavedJobs" />}
    {me.role === 'hr' && <Go label="My Company" to="MyCompany" />}
    {me.role === 'hr' && <Go label="Contact requests" to="CompanyRequests" />}
    {me.role === 'hr' && <Go label="My Jobs & Applicants" to="MyJobs" />}
    {me.role === 'engineer' && membership?.status === 'approved' && <Go label="My Jobs & Applicants" to="MyJobs" />}
    {me.role === 'hr' && <Go label="Archive" to="Archive" />}
    {me.role === 'hr' && <Go label="Plans" to="Plans" />}
    <Go label="Edit profile" to="EditProfile" />
    <Btn title="Logout" danger onPress={logout} />
  </>);
}

export function Profile({ navigation }) {
  const { me, uploadAvatar, experiences, portfolio } = useApp();
  const { t } = useTheme();
  const [tab, setTab] = useState(me.role === 'engineer' ? 'About' : 'Settings');
  const pickPhoto = async () => {
    const r = await ImagePicker.launchImageLibraryAsync({ mediaTypes: ImagePicker.MediaTypeOptions.Images, allowsEditing: true, aspect: [1, 1], quality: 0.6 });
    if (r.canceled) return;
    const x = await uploadAvatar(r.assets[0].uri);
    if (!x.ok) Alert.alert('Upload failed', x.msg);
  };
  const isEng = me.role === 'engineer';
  return (
    <Screen>
      <Row style={{ justifyContent: 'flex-end', marginTop: 24 }}>
        <TouchableOpacity onPress={() => navigation.navigate('EditProfile')}><Ionicons name="create-outline" size={24} color={t.y} /></TouchableOpacity>
      </Row>
      <View style={{ alignItems: 'center', marginBottom: 10 }}>
        <TouchableOpacity onPress={pickPhoto}>
          <Avatar name={me.name} uri={me.avatarUrl} size={96} />
          <View style={{ position: 'absolute', right: 8, bottom: 0, backgroundColor: t.y, borderRadius: 12, padding: 4 }}><Ionicons name="camera" size={14} color="#1a1300" /></View>
        </TouchableOpacity>
        <Row style={{ marginTop: 8 }}><Txt b s={21}>{me.name} </Txt><Verified on={me.verified === 'Verified'} size={19} /></Row>
        <Txt m>{me.role === 'hr' ? `${me.title || 'HR'} · ${me.company || ''}` : me.title || me.role}</Txt>
        {isEng && <Txt m s={13}>{me.city || '—'}, Egypt</Txt>}
      </View>
      {isEng ? <>
        <Card><Txt b>Profile {completeness(me, experiences, portfolio)}% complete</Txt>
          <Txt m s={13}>Add a photo, summary, 3+ skills, CV, experience, phone and portfolio to reach 100%.</Txt></Card>
        <Tabs items={['About', 'Skills', 'Portfolio', 'CV', 'Settings']} value={tab} onChange={setTab} />
        {tab === 'Settings' ? <SettingsPanel navigation={navigation} /> : <ProfileBodyNoTabs tab={tab} u={me} navigation={navigation} />}
      </> : <SettingsPanel navigation={navigation} />}
    </Screen>
  );
}
function ProfileBodyNoTabs({ tab, u, navigation }) {
  const { fileUrl, cvAccess, uploadCv } = useApp();
  const { t } = useTheme();
  const pickCv = async () => {
    const r = await DocumentPicker.getDocumentAsync({ type: ['application/pdf', 'application/msword', 'application/vnd.openxmlformats-officedocument.wordprocessingml.document'] });
    if (r.canceled) return;
    const x = await uploadCv(r.assets[0]);
    Alert.alert(x.ok ? 'Done' : 'Upload failed', x.ok ? 'CV uploaded.' : x.msg);
  };
  if (tab === 'About') return (<>
    <Txt b s={16}>Professional Summary</Txt><Txt m style={{ marginTop: 4 }}>{u.summary || '—'}</Txt>
    <Txt b s={16} style={{ marginTop: 14 }}>Department</Txt><Txt m>{u.dept}{u.specialization ? ' · ' + u.specialization : ''}</Txt>
      {!!u.university && <Txt m s={13}>{u.university}{u.gradYear ? ' · Class of ' + u.gradYear : ''}</Txt>}
    <ExperienceList userId={u.id} />
    <Btn title="Edit experience & education" outline onPress={() => navigation.navigate('MyExperience')} />
  </>);
  if (tab === 'Skills') return (<>
    <Chips>{(u.skills || []).map((s) => <Chip key={s} label={u.skillLevels?.[s] ? `${s} · ${u.skillLevels[s]}` : s} />)}</Chips>
    {!(u.skills || []).length && <Txt m>No skills added yet.</Txt>}
    <Btn title="Edit skills" outline onPress={() => navigation.navigate('EditProfile')} />
  </>);
  if (tab === 'Portfolio') return (<><PortfolioList userId={u.id} /><Btn title="Manage portfolio" outline onPress={() => navigation.navigate('MyPortfolio')} /></>);
  return (
    <Card>
      <Row><Ionicons name="document-text" size={28} color={t.y} style={{ marginRight: 10 }} /><View style={{ flex: 1 }}><Txt b>{u.cv || (u.hasCv ? 'CV on file' : 'No CV uploaded')}</Txt>
        <Txt m s={13}>Sent when you apply, and to companies whose request you accept.</Txt></View></Row>
      {u.hasCv && <Btn title="View CV" onPress={() => viewCv(cvAccess, fileUrl, u)} />}
      <Btn title={u.hasCv ? 'Replace CV' : 'Upload CV'} outline onPress={pickCv} />
    </Card>
  );
}
