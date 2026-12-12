import React, { useState } from 'react';
import { View, Alert, Linking, Modal, Pressable } from 'react-native';
import { useTheme } from '../theme';
import * as FileSystem from 'expo-file-system';
import * as Sharing from 'expo-sharing';
import { Screen, Txt, Btn, Card, Chip, Chips, Field, Row, Avatar, EmptyState, LoadError, timeAgo, Tabs, Banner, fmtDate, isExpired } from '../ui';
import { useApp, DEPTS, TYPES, STATUSES } from '../store';
import { suggestionsFor } from '../skills';
import { ArchiveList } from './Company';

const ago = timeAgo;

export function MyJobs({ navigation }) {
  const { jobs, me, activeCount, toggleJob, raiseLimit, subscriptions, settings, apps, viewedApps, myCompany } = useApp();
  const [tab, setTab] = useState('Jobs');
  // a job past its 30 days moves to the Archive tab
  const mine = jobs.filter((j) => j.hrId === me.id && !isExpired(j));
  const sub = subscriptions.find((s) => s.hrId === me.id && s.status === 'active');
  return (
    <Screen>
      <LoadError />
      <Tabs items={['Jobs', 'Archive']} value={tab} onChange={setTab} />
      {tab === 'Archive' ? <ArchiveList /> : <>
        <Card>
          <Txt b>Credits</Txt>
          {myCompany
            ? <Txt m s={13}>{myCompany.credits} credits · free job this month: {myCompany.free_job_used_this_month ? 'used' : 'available'}</Txt>
            : <Txt m s={13}>Your company is set up when your account is verified.</Txt>}
          {(settings.enforce_packages || !!sub) && <Txt m s={13} style={{ marginTop: 4 }}>{sub ? `${sub.name} · ${sub.jobs} jobs & ${sub.cvs} CV views / month · until ${fmtDate(sub.ends)}`
            : 'No active package. Contact the owner to subscribe.'}</Txt>}
          <Btn small outline title="Plans" onPress={() => navigation.navigate('Plans')} style={{ marginTop: 8, alignSelf: 'flex-start' }} />
        </Card>
        <Btn title="Post a Job" onPress={() => navigation.navigate('PostJob')} style={{ marginBottom: 12 }} />
        {mine.length === 0 && <Txt m>You have not posted any jobs yet.</Txt>}
        {mine.map((j) => (
          <Card key={j.id}>
            <Row style={{ justifyContent: 'space-between' }}><Txt b numberOfLines={2} style={{ flex: 1 }}>{j.title}</Txt><Chip label={!j.published ? 'Under review' : j.open ? 'Open' : 'Closed'} on={j.open && j.published} /></Row>
            <Row style={{ flexWrap: 'wrap' }}>
              {j.isFree && <Chip label="Free job" />}
              {!!j.expiresOn && <Chip label={'Until ' + fmtDate(j.expiresOn)} />}
            </Row>
            <Txt m s={13}>{ago(j.date)} · {activeCount(j.id)}{j.limit ? ' / ' + j.limit : ''} applicants · {apps.filter((a) => a.jobId === j.id && viewedApps.includes(a.id)).length} CVs reviewed</Txt>
            <Row style={{ flexWrap: 'wrap' }}>
              <Btn title="Edit" outline onPress={() => navigation.navigate('EditJob', { id: j.id })} style={{ width: '48%', margin: 2 }} />
              <Btn title="Applicants" onPress={() => navigation.navigate('Applicants', { id: j.id })} style={{ width: '48%', margin: 2 }} />
              <Btn title={j.open ? 'Close' : 'Reopen'} outline onPress={() => toggleJob(j.id)} style={{ width: '48%', margin: 2 }} />
              <Btn title="+5 limit" outline onPress={() => raiseLimit(j.id)} style={{ width: '48%', margin: 2 }} /></Row>
            <Btn title="Duplicate job" outline onPress={() => navigation.navigate('PostJob', { copyFrom: j.id })} />
          </Card>))}
      </>}
    </Screen>
  );
}

const JobForm = ({ f, set, settings }) => (
  <>
    <Field label="Job title" helper="For example Site Electrical Engineer." placeholder="Job title" value={f.title} onChangeText={set('title')} />
    <Field label="Job description" helper="What the engineer will do, in a few lines." placeholder="Job description" multiline value={f.desc} onChangeText={set('desc')} />
    <Field label="Requirements & skills" helper="Degree, years, tools and certificates you need." placeholder="Requirements & skills" multiline value={f.reqs} onChangeText={set('reqs')} />
    <Txt m style={{ marginBottom: 6 }}>Department</Txt>
    <Chips>{DEPTS.map((d) => <Chip key={d} label={d} on={f.dept === d} onPress={() => set('dept')(d)} />)}</Chips>
    <Field label="Specialization" helper="For example Power Systems or HVAC." placeholder="Specialization" value={f.specialization} onChangeText={set('specialization')} />
    <Txt m style={{ marginBottom: 6 }}>Required skills (used to match engineers)</Txt>
    <Chips>{suggestionsFor(f.dept).map((s) => {
      const on = (f.skills || []).includes(s);
      return <Chip key={s} label={s} on={on} onPress={() => set('skills')(on ? f.skills.filter((x) => x !== s) : [...(f.skills || []), s])} />;
    })}</Chips>
    <Txt m style={{ marginBottom: 6 }}>Employment type</Txt>
    <Chips>{TYPES.map((d) => <Chip key={d} label={d} on={f.type === d} onPress={() => set('type')(d)} />)}</Chips>
    <Field label="Location" helper="City or governorate of the workplace." placeholder="City / governorate" value={f.city} onChangeText={set('city')} />
    <Field label="Years of experience" helper="Minimum years. Numbers only." placeholder="Years of experience" keyboardType="numeric" value={f.exp} onChangeText={set('exp')} />
    <Field label="Max applicants" helper="Leave empty for no limit. The job closes when it is full." placeholder="Max applicants" keyboardType="numeric" value={f.limit} onChangeText={set('limit')} />
    {settings.featured_enabled && <>
      <Txt m style={{ marginBottom: 6 }}>Featured listing</Txt>
      <Chips>
        <Chip label="No" on={!f.featured} onPress={() => set('featured')(false)} />
        <Chip label={`Yes · 7 days · ${settings.featured_credit_cost ?? 1} credit${Number(settings.featured_credit_cost ?? 1) === 1 ? '' : 's'}`} on={!!f.featured} onPress={() => set('featured')(true)} />
      </Chips>
    </>}
  </>
);

export function PostJob({ navigation, route }) {
  const { postJob, settings, jobOf, myCompany, searchPeople } = useApp();
  const [f, setF] = useState(() => {
    const src = route?.params?.copyFrom ? jobOf(route.params.copyFrom) : null;
    if (!src) return { title: '', desc: '', reqs: '', city: '', exp: '', limit: '', dept: 'Electrical', type: 'Full-Time', specialization: '', featured: false, skills: [] };
    return { title: src.title, desc: src.desc, reqs: src.reqs, city: src.city || '', exp: String(src.exp || ''), limit: src.limit ? String(src.limit) : '',
      dept: src.dept, type: src.type, specialization: src.specialization || '', featured: false, skills: src.requiredSkills || [] };
  });
  const set = (k) => (v) => setF((p) => ({ ...p, [k]: v }));
  // the server decides (post_job). This only tells the company early, before they type everything and fail.
  const noCredit = !!myCompany && !!myCompany.free_job_used_this_month && myCompany.credits <= 0;
  const offerPlans = (msg) => Alert.alert('No job credits', msg || 'The free job of this month is used. Choose a job pack to post this job.',
    [{ text: 'Not now', style: 'cancel' }, { text: 'See plans', onPress: () => navigation.navigate('Plans') }]);
  const submit = async () => {
    if (!f.title || !f.desc) return Alert.alert('Missing info', 'Title and description are required.');
    if (noCredit) return offerPlans();
    const r = await postJob({ ...f, exp: +f.exp || 0, limit: f.limit ? +f.limit : null });
    if (!r.ok && /credit/i.test(r.msg || '')) return offerPlans(r.msg);
    Alert.alert(r.ok ? 'Submitted for review' : 'Cannot post', r.ok && r.free ? r.msg + ' This was your free job of the month.' : r.msg);
    if (!r.ok) return;
    // engineers who fit the job (verified, matching skill or department): offer them before the job is even published
    const m = await searchPeople({ skill: (f.skills || [])[0], dept: f.dept }, 0);
    if (m.ok && m.rows.length > 0) navigation.replace('JobMatches', { jobId: r.id, rows: m.rows.slice(0, 5), skills: f.skills || [] });
    else navigation.goBack();
  };
  return (
    <Screen>
      {myCompany && (noCredit
        ? <Banner tone="err" icon="alert-circle-outline" title="No job credits" body="The free job of this month is used. Choose a job pack to post another job." action="See plans" onAction={() => navigation.navigate('Plans')} />
        : <Banner icon="pricetag-outline" title={myCompany.free_job_used_this_month ? `This job uses 1 of your ${myCompany.credits} credits` : 'This job is free'}
            body={myCompany.free_job_used_this_month ? 'The first job of each month is free. After that each job uses one credit.' : 'The first job of each month is free for every company.'} />)}
      <JobForm f={f} set={set} settings={settings} />
      <Btn title="Publish job" onPress={submit} />
    </Screen>
  );
}

export function EditJob({ route, navigation }) {
  const { jobOf, updateJob, settings } = useApp();
  const j = jobOf(route.params.id);
  const [f, setF] = useState(() => j ? {
    title: j.title, desc: j.desc, reqs: j.reqs, city: j.city || '', exp: String(j.exp || ''),
    limit: j.limit ? String(j.limit) : '', dept: j.dept, type: j.type, specialization: j.specialization || '', featured: false, skills: j.requiredSkills || [],
  } : {});
  if (!j) return <Screen><EmptyState icon="alert-circle-outline" title="Job not found" /></Screen>;
  const set = (k) => (v) => setF((p) => ({ ...p, [k]: v }));
  const save = async () => {
    if (!f.title || !f.desc) return Alert.alert('Missing info', 'Title and description are required.');
    const r = await updateJob(j.id, { ...f, exp: +f.exp || 0, limit: f.limit ? +f.limit : null });
    Alert.alert(r.ok ? 'Saved' : 'Failed', r.ok ? r.msg : r.msg);
    if (r.ok) navigation.goBack();
  };
  return (
    <Screen>
      <JobForm f={f} set={set} settings={{ ...settings, featured_enabled: false }} />
      <Btn title="Save changes" onPress={save} />
    </Screen>
  );
}

const waMsg = (name, title) => `أهلاً ${name}، شفت طلبك لوظيفة "${title}" على NEXORA، وحابين نتكلم.`;

export function Applicants({ route, navigation }) {
  const [picking, setPicking] = useState(null);
  const { t } = useTheme();
  const { jobOf, apps, userOf, setStatus, toggleJob, activeCount, fileUrl, cvAccess, downloadAllCvs, markCvViewed } = useApp();
  const j = jobOf(route.params.id);
  React.useLayoutEffect(() => navigation.setOptions({ title: j ? j.title : 'Applicants' }), [j]);
  if (!j) return <Screen><EmptyState icon="alert-circle-outline" title="Job not found" /></Screen>;
  const list = apps.filter((a) => a.jobId === j.id);
  const zip = async () => {
    const r = await downloadAllCvs(j.id);
    if (!r.ok) return Alert.alert('ZIP', r.msg);
    const uri = FileSystem.cacheDirectory + r.name.replace(/[^\w.\-]/g, '_');
    await FileSystem.writeAsStringAsync(uri, r.base64, { encoding: FileSystem.EncodingType.Base64 });
    await Sharing.shareAsync(uri, { mimeType: 'application/zip', UTI: 'public.zip-archive' });
  };
  const exportCsv = async () => {
    const rows = [['Name', 'Department', 'Years', 'Status', 'Applied', 'City', 'Phone'],
      ...list.map((a) => { const u = userOf(a.userId) || {}; return [u.name, u.dept, u.exp, a.status, a.date, u.city, !!u.phone ? u.phone : '']; })];
    const csv = rows.map((r) => r.map((v) => `"${String(v ?? '').replace(/"/g, '""')}"`).join(',')).join('\n');
    const uri = FileSystem.cacheDirectory + `applicants-${j.id.slice(0, 8)}.csv`;
    await FileSystem.writeAsStringAsync(uri, '\ufeff' + csv);
    await Sharing.shareAsync(uri, { mimeType: 'text/csv' });
  };
  const confirmStatus = (a, s) => Alert.alert('Change status?',
    `${userOf(a.userId)?.name || 'Applicant'} → ${s}. The applicant will be notified.`,
    [{ text: 'Cancel', style: 'cancel' }, { text: 'Confirm', onPress: async () => {
      const r = await setStatus(a.id, s);
      if (!r.ok) Alert.alert('Failed', r.msg);
    } }]);
  const viewCv = async (a, u) => {
    const v = await markCvViewed(a.id);
    if (!v.ok) return Alert.alert('CV', v.msg);
    const path = a.cvPath || (await cvAccess(u.id)).path; // snapshot CV sent with the application
    const url = path ? await fileUrl('cvs', path) : null;
    if (url) Linking.openURL(url); else Alert.alert('CV', 'No CV uploaded.');
  };
  return (
    <Screen>
      <Row style={{ justifyContent: 'space-between', flexWrap: 'wrap' }}><Txt m>{activeCount(j.id)}{j.limit ? ' / ' + j.limit : ''} applicants · {j.open ? 'Open' : 'Closed'}</Txt>
        <Chip label={j.open ? 'Close job' : 'Reopen'} onPress={() => toggleJob(j.id)} />
          <Chip label="Edit job" onPress={() => navigation.navigate('EditJob', { id: j.id })} />
          <Chip label="Export CSV" onPress={exportCsv} /></Row>
      <Btn title="Download all CVs (ZIP)" outline onPress={zip} />
      {list.length === 0 && <EmptyState icon="people-outline" title="No applicants yet" body="Share the job or check back later." />}
      {list.map((a) => {
        const u = userOf(a.userId);
        if (!u) return null;
        return (
          <Card key={a.id} style={{ marginTop: 10 }}>
            <Row><Avatar name={u.name} uri={u.avatarUrl} /><View style={{ flex: 1 }}><Txt b numberOfLines={1} onPress={() => navigation.navigate('EngineerProfile', { id: u.id })}>{u.name}</Txt>
              <Txt m s={13} numberOfLines={2}>{u.dept} · {u.exp} yrs · Applied {fmtDate(a.date)}</Txt></View></Row>
            <Row><Btn title="View CV" outline onPress={() => viewCv(a, u)} style={{ flex: 1 }} />
              {!!u.phone && <Btn title="Call" outline onPress={() => Linking.openURL('tel:' + u.phone)} style={{ flex: 1, marginLeft: 6 }} />}
              {!!u.phone && <Btn title="WhatsApp" outline onPress={() => { const d = u.phone.replace(/\D/g, ''); Linking.openURL('https://wa.me/' + (d.startsWith('0') ? '20' + d.slice(1) : d) + '?text=' + encodeURIComponent(waMsg(u.name, j.title))); }} style={{ flex: 1, marginLeft: 6 }} />}
              {!!u.email && <Btn title="Email" outline onPress={() => Linking.openURL('mailto:' + u.email)} style={{ flex: 1, marginLeft: 6 }} />}</Row>
            <Txt m s={13} style={{ marginVertical: 8 }}>Status</Txt>
            <Btn small outline title={`Status: ${a.status}`} onPress={() => setPicking(a.id)} />
            <Modal transparent visible={picking === a.id} animationType="fade" onRequestClose={() => setPicking(null)}>
              <Pressable style={{ flex: 1, backgroundColor: 'rgba(0,0,0,0.5)', justifyContent: 'flex-end' }} onPress={() => setPicking(null)}>
                <View style={{ backgroundColor: t.card, padding: 16, borderTopLeftRadius: 16, borderTopRightRadius: 16 }}>
                  <Txt b s={16} style={{ marginBottom: 8 }}>Change status</Txt>
                  {STATUSES.filter((s) => s !== 'Withdrawn').map((s) => (
                    <Btn key={s} outline={a.status !== s} title={s} onPress={() => { setPicking(null); confirmStatus(a, s); }} />
                  ))}
                  <Btn outline title="Cancel" onPress={() => setPicking(null)} />
                </View>
              </Pressable>
            </Modal>
            {a.status === 'Withdrawn' && <Txt m s={13}>Withdrawn by the engineer.</Txt>}
          </Card>);
      })}
    </Screen>
  );
}
