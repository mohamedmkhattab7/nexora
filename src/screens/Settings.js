import React, { useState } from 'react';
import * as FileSystem from 'expo-file-system';
import * as Sharing from 'expo-sharing';
import { Alert, View, Switch } from 'react-native';
import * as DocumentPicker from 'expo-document-picker';
import { Screen, Txt, Btn, Card, Chip, Chips, Field, Row } from '../ui';
import { useTheme } from '../theme';
import { useApp, DEPTS, LEVELS, VERIFY_KINDS, AVAILABLE } from '../store';
import { suggestionsFor } from '../skills';

// Verification: engineers pick one of three documents and upload it; a rejected HR fixes the LinkedIn link and sends it again.
// The server (submit_verification / hr_resubmit) decides whether the request is allowed.
export function VerificationCard() {
  const { me, submitVerification, hrResubmit } = useApp();
  const [kind, setKind] = useState('syndicate');
  const [lk, setLk] = useState(me.linkedin || '');
  const [busy, setBusy] = useState(false);
  const redo = ['Not Submitted', 'Rejected', 'Resubmission Required'].includes(me.verified);
  const sendDoc = async () => {
    const r = await DocumentPicker.getDocumentAsync({ type: ['application/pdf', 'image/*'], copyToCacheDirectory: true });
    if (r.canceled) return;
    setBusy(true);
    const x = await submitVerification(kind, r.assets[0]);
    setBusy(false);
    Alert.alert(x.ok ? 'Sent' : 'Could not send', x.msg || (x.ok ? 'Your document is under review.' : ''));
  };
  const resend = async () => {
    setBusy(true);
    const x = await hrResubmit(lk);
    setBusy(false);
    Alert.alert(x.ok ? 'Sent' : 'Could not send', x.msg || '');
  };
  if (me.role !== 'engineer' && me.role !== 'hr') return null;
  return (
    <Card>
      <Row style={{ justifyContent: 'space-between' }}><Txt b>Verification</Txt><Chip label={me.verified} on={me.verified === 'Verified'} /></Row>
      {me.verified === 'Verified' && <Txt m s={13}>Your account is verified.</Txt>}
      {me.verified === 'Pending Review' && <Txt m s={13}>{me.role === 'hr' ? 'Your company is under review by the owner.' : 'Your document is under review. You will get a notification when it is done.'}</Txt>}
      {me.role === 'engineer' && redo && <>
        <Txt m s={13} style={{ marginTop: 4 }}>
          {me.verified === 'Not Submitted' ? 'Verify your account to apply to jobs and appear in the directory companies search.' : 'Your last document was not accepted. Send a clearer one.'}
        </Txt>
        <Txt b s={13} style={{ marginTop: 10, marginBottom: 6 }}>Which document are you sending?</Txt>
        <Chips>{VERIFY_KINDS.map(([k, label]) => <Chip key={k} label={label} on={kind === k} onPress={() => setKind(k)} />)}</Chips>
        <Txt m s={12}>PDF or a clear photo. The owner deletes the file after approving it.</Txt>
        <Btn title={busy ? 'Please wait...' : 'Choose file and send'} onPress={busy ? undefined : sendDoc} />
      </>}
      {me.role === 'hr' && (me.verified === 'Rejected' || me.verified === 'Resubmission Required') && <>
        <Txt m s={13} style={{ marginTop: 4, marginBottom: 8 }}>The owner could not confirm your company. Check the LinkedIn link and send it again.</Txt>
        <Field label="Company LinkedIn link" helper="Example: linkedin.com/company/your-company" placeholder="linkedin.com/company/..." autoCapitalize="none" value={lk} onChangeText={setLk} />
        <Btn title={busy ? 'Please wait...' : 'Send again'} onPress={busy ? undefined : resend} />
      </>}
    </Card>
  );
}

// The screen the "Verify now" buttons open (Home banner, job screen, job cards)
export function Verify() {
  const { me } = useApp();
  return (
    <Screen>
      {me.role === 'engineer' && <Card>
        <Txt b>Why verify?</Txt>
        <Txt m s={13} style={{ marginTop: 4 }}>Verified engineers can apply to jobs and appear in the directory that companies search. Until then you can browse jobs, build your profile, upload your CV and save jobs.</Txt>
      </Card>}
      <VerificationCard />
    </Screen>
  );
}

export function EditProfile({ navigation }) {
  const { me, updateProfile, deleteAccount, changePassword, exportMyData } = useApp();
  const isEng = me.role === 'engineer';
  const isHr = me.role === 'hr';
  const [f, setF] = useState({
    name: me.name || '', phone: me.phone || '', title: me.title || '', city: me.city || '',
    exp: me.exp ? String(me.exp) : '', summary: me.summary || '', dept: me.dept || 'Electrical',
    specialization: me.specialization || '', company: me.company || '', linkedin: me.linkedin || '', currentCompany: me.currentCompany || '', university: me.university || '', gradYear: me.gradYear ? String(me.gradYear) : '',
    looking: !!me.looking, availableIn: me.availableIn || null, relocate: !!me.relocate,
  });
  const { t } = useTheme();
  const [skills, setSkills] = useState(me.skills || []);
  const [levels, setLevels] = useState(me.skillLevels || {});
  const [newSkill, setNewSkill] = useState('');
  const [newPw, setNewPw] = useState('');
  const [curPw, setCurPw] = useState('');
  const set = (k) => (v) => setF((p) => ({ ...p, [k]: v }));
  const pickSkill = (s) => { if (skills.includes(s)) return; setSkills([...skills, s]); setLevels({ ...levels, [s]: 'Intermediate' }); };
  const changePw = async () => {
    if (newPw.length < 6) return Alert.alert('Weak password', 'Use at least 6 characters.');
    const r = await changePassword(newPw, curPw);
    if (r.ok) setCurPw('');
    Alert.alert(r.ok ? 'Done' : 'Failed', r.ok ? 'Password changed.' : r.msg);
    if (r.ok) setNewPw('');
  };

  const addSkill = () => {
    const s = newSkill.trim();
    if (!s || skills.includes(s)) return;
    setSkills([...skills, s]);
    setLevels({ ...levels, [s]: 'Intermediate' });
    setNewSkill('');
  };
  const [editSkill, setEditSkill] = useState(null);
  const removeSkill = (s) => {
    setSkills(skills.filter((x) => x !== s));
    const l = { ...levels }; delete l[s]; setLevels(l); setEditSkill(null);
  };
  const exportData = async () => {
    const r = await exportMyData();
    if (!r.ok) return Alert.alert('Export failed', r.msg);
    const uri = FileSystem.cacheDirectory + 'nexora-my-data.json';
    await FileSystem.writeAsStringAsync(uri, JSON.stringify(r.data, null, 2));
    await Sharing.shareAsync(uri, { mimeType: 'application/json' });
  };
  const save = async () => {
    if (!f.name) return Alert.alert('Missing info', 'Name is required.');
    const r = await updateProfile({ ...f, exp: +f.exp || 0, skills, skillLevels: levels });
    Alert.alert(r.ok ? 'Saved' : 'Failed', r.ok ? 'Your profile was updated.' : r.msg);
    if (r.ok) navigation.goBack();
  };
  const confirmDelete = () => Alert.alert(
    'Delete account',
    'This permanently deletes your profile, CV, portfolio, experience and applications. This cannot be undone.',
    [
      { text: 'Cancel', style: 'cancel' },
      { text: 'Delete', style: 'destructive', onPress: async () => {
        const r = await deleteAccount();
        if (!r.ok) Alert.alert('Failed', r.msg);
      } },
    ]);

  return (
    <Screen>
      <Field label="Full name" helper="As it should appear to companies." placeholder="Full name" value={f.name} onChangeText={set('name')} />
      <Field label="Phone" helper="Companies see it only after you accept their request." placeholder="Phone" keyboardType="phone-pad" value={f.phone} onChangeText={set('phone')} />
      {isEng && <>
        <Card>
          <Txt b>Job search</Txt>
          <Txt m s={13} style={{ marginBottom: 6 }}>Companies filter the directory by these. Only verified engineers appear in it.</Txt>
          <Row style={{ justifyContent: 'space-between', paddingVertical: 6 }}><Txt style={{ flex: 1 }}>Looking for a job now</Txt>
            <Switch value={!!f.looking} onValueChange={set('looking')} trackColor={{ true: t.y }} /></Row>
          <Txt s={13} style={{ marginTop: 6, marginBottom: 6 }}>When can you start?</Txt>
          <Chips>{AVAILABLE.map(([k, label]) => <Chip key={k} label={label} on={f.availableIn === k} onPress={() => set('availableIn')(f.availableIn === k ? null : k)} />)}</Chips>
          <Row style={{ justifyContent: 'space-between', paddingVertical: 6 }}><Txt style={{ flex: 1 }}>Open to relocating to another governorate</Txt>
            <Switch value={!!f.relocate} onValueChange={set('relocate')} trackColor={{ true: t.y }} /></Row>
        </Card>
        <Field label="Current job position" helper="Your title today, for example Site Engineer." placeholder="Current job position" value={f.title} onChangeText={set('title')} />
        <Field label="Current company" helper="Optional." placeholder="Current company" value={f.currentCompany} onChangeText={set('currentCompany')} />
        <Field label="University" helper="For example Cairo University." placeholder="University" value={f.university} onChangeText={set('university')} />
        <Field label="Graduation year" helper="Four digits, for example 2019." placeholder="Graduation year" keyboardType="numeric" value={f.gradYear} onChangeText={set('gradYear')} />
        <Field label="City / Governorate" helper="Where you work or want to work." placeholder="City / Governorate" value={f.city} onChangeText={set('city')} />
        <Field label="Years of experience" helper="Numbers only." placeholder="Years of experience" keyboardType="numeric" value={f.exp} onChangeText={set('exp')} />
        <Txt m style={{ marginBottom: 6 }}>Department</Txt>
        <Chips>{DEPTS.map((d) => <Chip key={d} label={d} on={f.dept === d} onPress={() => set('dept')(d)} />)}</Chips>
        <Field label="Specialization" helper="For example Power Systems or HVAC." placeholder="Specialization" value={f.specialization} onChangeText={set('specialization')} />
        <Field label="Professional summary" helper="Two or three lines about your work." placeholder="Professional summary" multiline value={f.summary} onChangeText={set('summary')} />
        <Txt m style={{ marginBottom: 6 }}>Skills (tap a skill for options)</Txt>
        <Chips>{skills.map((s) => <Chip key={s} label={`${s} · ${levels[s] || 'Intermediate'}`} on={editSkill === s} onPress={() => setEditSkill(editSkill === s ? null : s)} />)}</Chips>
        {!!editSkill && skills.includes(editSkill) && <View style={{ marginBottom: 8 }}>
          <Txt m s={13} style={{ marginBottom: 4 }}>Level for {editSkill}</Txt>
          <Chips>{LEVELS.map((lv) => <Chip key={lv} label={lv} on={(levels[editSkill] || 'Intermediate') === lv} onPress={() => setLevels({ ...levels, [editSkill]: lv })} />)}</Chips>
          <Btn small outline title={`Remove ${editSkill}`} danger onPress={() => removeSkill(editSkill)} />
        </View>}
        <Field label="Add a skill" helper="Type it and tap Add skill." placeholder="Add a skill" value={newSkill} onChangeText={setNewSkill} />
        <Txt m s={13} style={{ marginBottom: 4 }}>Suggested for {f.dept}:</Txt>
        <Chips>{suggestionsFor(f.dept).filter((s) => !skills.includes(s)).map((s) => <Chip key={s} label={'+ ' + s} onPress={() => pickSkill(s)} />)}</Chips>
        <Btn title="Add skill" outline onPress={addSkill} />
      </>}
      {isHr && <>
        <Field label="Company name" helper="Read-only: it is the company record's name, shared by the whole team. The NEXORA team changes it." placeholder="Company name" value={f.company} editable={false} style={{ opacity: 0.7 }} />
        <Field label="LinkedIn profile" helper="Your company page or your own profile." placeholder="LinkedIn profile" autoCapitalize="none" value={f.linkedin} onChangeText={set('linkedin')} />
        <Field label="Your job position" helper="For example HR Manager." placeholder="Your job position" value={f.title} onChangeText={set('title')} />
      </>}
      <Field label="Current password" helper="Needed to change it." placeholder="Current password" secureTextEntry value={curPw} onChangeText={setCurPw} />
      <Field label="New password" helper="6 characters or more." placeholder="New password" secureTextEntry value={newPw} onChangeText={setNewPw} />
      <Btn title="Change password" outline onPress={changePw} />
      <Btn title="Save" onPress={save} />
      <Btn title="Saved searches" outline onPress={() => navigation.navigate('SavedSearches')} />
      <Btn title="Export my data" outline onPress={exportData} />
      <Btn title="Privacy policy" outline onPress={() => navigation.navigate('Privacy')} />
      <Btn title="Delete my account" danger onPress={confirmDelete} />
    </Screen>
  );
}

export function Privacy() {
  const sections = [
    ['What we collect', 'Account data (name, email, phone), your professional profile, CV, portfolio files, experience and education, and verification documents.'],
    ['Who sees what', 'Another engineer sees your profile, skills and experience. Only a verified company sees your profile in the directory, and your CV opens in two cases only: you applied to its job, or you accepted a contact request from it. Your phone and email appear only after you accept the request. Verification documents are seen by the NEXORA team only and are deleted after review.'],
    ['Storage', 'CVs, portfolio files and verification documents are private: they open through short-lived links, and only people the rules allow can open them. Profile photos are public links that are hard to guess; they are not listed anywhere.'],
    ['Your choices', 'You control whether your portfolio is visible (always visible to engineers, and you choose whether companies see it), your push notifications, and sending a verification document, from Profile. Your CV has no "public" switch: it is shared by accepting a request or by applying.'],
    ['Deleting your account', 'You can delete your account from Edit profile. Your profile, files, portfolio, experience and applications are removed.'],
    ['Terms of use', 'NEXORA connects engineers, companies and recruiters. Provide accurate information, do not post fake jobs or profiles, and respect other users. Accounts that break these rules can be suspended.'],
    ['Safety', 'Report anything suspicious from the job or profile screen. The team reviews every job before it is published.'],
    ['Contact', 'For privacy questions, contact the NEXORA team through the app.'],
  ];
  return (
    <Screen>
      {sections.map(([h, b]) => (
        <Card key={h}><Txt b>{h}</Txt><Txt m s={13} style={{ marginTop: 4 }}>{b}</Txt></Card>
      ))}
    </Screen>
  );
}
