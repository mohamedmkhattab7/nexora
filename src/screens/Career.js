import React, { useState } from 'react';
import { View, Alert, Linking, Switch } from 'react-native';
import * as DocumentPicker from 'expo-document-picker';
import { Screen, Txt, Btn, Card, Chip, Chips, Field, Row } from '../ui';
import { useTheme } from '../theme';
import { useApp } from '../store';

const fmt = (d) => (d ? d.slice(0, 7) : '');
const span = (x) => `${fmt(x.start)} – ${x.current ? 'Present' : fmt(x.end)}`;
const validMonth = (s) => /^\d{4}-(0[1-9]|1[0-2])$/.test(s || '');
const confirmDelete = (title, onYes) => Alert.alert('Delete', `Delete "${title}"?`, [
  { text: 'Cancel', style: 'cancel' },
  { text: 'Delete', style: 'destructive', onPress: onYes },
]);

export async function openPortfolioItem(fileUrl, x) {
  if (x.kind === 'link') return Linking.openURL(x.url);
  const url = await fileUrl('portfolio', x.filePath);
  if (url) Linking.openURL(url); else Alert.alert('File', 'Could not open this file.');
}

// ---------- read-only sections shown on another engineer's profile ----------
export function ExperienceList({ userId }) {
  const { experiences } = useApp();
  const list = experiences.filter((x) => x.userId === userId);
  if (!list.length) return null;
  return (<>
    <Txt b s={16} style={{ marginTop: 16, marginBottom: 6 }}>Experience & Education</Txt>
    {list.map((x) => (
      <Card key={x.id}>
        <Txt b>{x.title}</Txt>
        <Txt m>{x.org}</Txt>
        <Txt m s={13}>{x.kind === 'education' ? 'Education' : 'Work'} · {span(x)}</Txt>
        {!!x.desc && <Txt s={13} style={{ marginTop: 6 }}>{x.desc}</Txt>}
      </Card>))}
  </>);
}

export function PortfolioList({ userId }) {
  const { portfolio, fileUrl } = useApp();
  const list = portfolio.filter((x) => x.userId === userId);
  if (!list.length) return null;
  return (<>
    <Txt b s={16} style={{ marginTop: 16, marginBottom: 6 }}>Portfolio</Txt>
    {list.map((x) => (
      <Card key={x.id} onPress={() => openPortfolioItem(fileUrl, x)}>
        <Txt b>{x.title}</Txt>
        <Txt m s={13}>{x.kind === 'link' ? x.url : x.fileName}</Txt>
      </Card>))}
  </>);
}

// ---------- My Portfolio (editable) ----------
export function MyPortfolio() {
  const { portfolio, me, addPortfolioLink, addPortfolioFile, deletePortfolio, setPortfolioPublic, fileUrl } = useApp();
  const { t } = useTheme();
  const [title, setTitle] = useState(''); const [url, setUrl] = useState('');
  const mine = portfolio.filter((x) => x.userId === me.id);
  const report = (r) => { if (!r.ok) Alert.alert('Failed', r.msg); };

  const addLink = async () => {
    if (!title || !url) return Alert.alert('Missing info', 'Title and link are required.');
    const r = await addPortfolioLink({ title, url, isPublic: false });
    report(r);
    if (r.ok) { setTitle(''); setUrl(''); }
  };
  const addFile = async () => {
    const res = await DocumentPicker.getDocumentAsync({ type: [
      'application/pdf', 'application/msword',
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document', 'image/*'] });
    if (res.canceled) return;
    const a = res.assets[0];
    const r = await addPortfolioFile(a, { title: title || a.name, isPublic: false });
    report(r);
    if (r.ok) setTitle('');
  };

  return (
    <Screen>
      <Txt b s={16} style={{ marginBottom: 8 }}>Add a project</Txt>
      <Txt m s={13} style={{ marginBottom: 8 }}>كل مشروع جديد بيبدأ "خاص". المهندسين التانيين بيشوفوه دايماً، والشركات بتشوفه بس لو فعّلت السويتش بتاعه.</Txt>
      <Field placeholder="Project title" value={title} onChangeText={setTitle} />
      <Field placeholder="Link (Google Drive, website...)" autoCapitalize="none" keyboardType="url" value={url} onChangeText={setUrl} />
      <Btn title="Add link" onPress={addLink} />
      <Btn title="Upload PDF / Word / image" outline onPress={addFile} />
      <Txt b s={16} style={{ marginTop: 18, marginBottom: 8 }}>My items ({mine.length})</Txt>
      {mine.length === 0 && <Txt m>No portfolio items yet.</Txt>}
      {mine.map((x) => (
        <Card key={x.id}>
          <Txt b>{x.title}</Txt>
          <Txt m s={13}>{x.kind === 'link' ? x.url : x.fileName}</Txt>
          <Row style={{ justifyContent: 'space-between', marginTop: 8 }}>
            <Txt s={13}>{x.isPublic ? 'Visible to others' : 'Private'}</Txt>
            <Switch value={x.isPublic} onValueChange={(v) => setPortfolioPublic(x, v)} trackColor={{ true: t.y }} />
          </Row>
          <Row>
            <Btn title="Open" outline onPress={() => openPortfolioItem(fileUrl, x)} style={{ flex: 1 }} />
            <Btn title="Delete" danger onPress={() => confirmDelete(x.title, () => deletePortfolio(x))} style={{ flex: 1, marginLeft: 8 }} />
          </Row>
        </Card>))}
    </Screen>
  );
}

// ---------- My Experience & Education (editable) ----------
const EMPTY = { kind: 'work', title: '', org: '', start: '', end: '', current: false, desc: '' };

export function MyExperience() {
  const { experiences, me, addExperience, updateExperience, deleteExperience } = useApp();
  const { t } = useTheme();
  const [f, setF] = useState(EMPTY);
  const [editId, setEditId] = useState(null);
  const mine = experiences.filter((x) => x.userId === me.id);
  const set = (k) => (v) => setF((prev) => ({ ...prev, [k]: v }));
  const reset = () => { setEditId(null); setF(EMPTY); };
  const edit = (x) => {
    setEditId(x.id);
    setF({ kind: x.kind, title: x.title, org: x.org, start: fmt(x.start), end: fmt(x.end), current: x.current, desc: x.desc });
  };

  const save = async () => {
    if (!f.title || !f.org) return Alert.alert('Missing info', 'Title and organization are required.');
    if (!validMonth(f.start)) return Alert.alert('Check start date', 'Use the format YYYY-MM, for example 2021-03.');
    if (!f.current && !validMonth(f.end)) return Alert.alert('Check end date', 'Enter an end date (YYYY-MM) or mark it as current.');
    if (!f.current && f.end < f.start) return Alert.alert('Check dates', 'End date is before the start date.');
    const r = editId ? await updateExperience(editId, f) : await addExperience(f);
    if (!r.ok) return Alert.alert('Failed', r.msg);
    reset();
  };

  return (
    <Screen>
      <Chips>{[['work', 'Work'], ['education', 'Education']].map(([k, l]) =>
        <Chip key={k} label={l} on={f.kind === k} onPress={() => set('kind')(k)} />)}</Chips>
      <Field placeholder={f.kind === 'education' ? 'Degree (e.g. B.Sc. Electrical Engineering)' : 'Job title'} value={f.title} onChangeText={set('title')} />
      <Field placeholder={f.kind === 'education' ? 'University' : 'Company'} value={f.org} onChangeText={set('org')} />
      <Field placeholder="Start (YYYY-MM)" value={f.start} onChangeText={set('start')} />
      <Row style={{ justifyContent: 'space-between', marginBottom: 6 }}>
        <Txt>Currently here</Txt>
        <Switch value={f.current} onValueChange={set('current')} trackColor={{ true: t.y }} />
      </Row>
      {!f.current && <Field placeholder="End (YYYY-MM)" value={f.end} onChangeText={set('end')} />}
      <Field placeholder="Description / achievements" multiline value={f.desc} onChangeText={set('desc')} />
      <Btn title={editId ? 'Save changes' : 'Add entry'} onPress={save} />
      {editId && <Btn title="Cancel edit" outline onPress={reset} />}

      <Txt b s={16} style={{ marginTop: 18, marginBottom: 8 }}>My entries ({mine.length})</Txt>
      {mine.length === 0 && <Txt m>Nothing added yet.</Txt>}
      {mine.map((x) => (
        <Card key={x.id} onPress={() => edit(x)}>
          <Txt b>{x.title}</Txt>
          <Txt m>{x.org}</Txt>
          <Txt m s={13}>{x.kind === 'education' ? 'Education' : 'Work'} · {span(x)}</Txt>
          <Btn title="Delete" danger onPress={() => confirmDelete(x.title, () => deleteExperience(x.id))} />
        </Card>))}
    </Screen>
  );
}
