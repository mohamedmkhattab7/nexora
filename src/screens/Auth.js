import React, { useState } from 'react';
import { View, Image, TouchableOpacity, Alert, Text, useWindowDimensions } from 'react-native';
import { LinearGradient } from 'expo-linear-gradient';
import { Ionicons } from '@expo/vector-icons';
import { Screen, Txt, Btn, Card, Field, Row, Chip, Chips, Logo } from '../ui';
import { useTheme } from '../theme';
import { useApp, DEPTS } from '../store';

const NAVY = '#0C101B';

export function Welcome({ navigation }) {
  const { width: W } = useWindowDimensions();
  const imgH = W * 0.8;
  return (
    <View style={{ flex: 1, backgroundColor: NAVY }}>
      <Image source={require('../../assets/welcome-bg.jpg')} style={{ position: 'absolute', top: 0, width: W, height: imgH }} resizeMode="cover" />
      <LinearGradient colors={['rgba(12,16,27,0)', NAVY]} style={{ position: 'absolute', top: imgH - 150, width: W, height: 160 }} />
      <View style={{ position: 'absolute', top: imgH - 70, width: W, alignItems: 'center' }}>
        <Logo size={118} />
        <Text style={{ color: '#fff', fontSize: 38, fontWeight: '900', letterSpacing: 5, marginTop: 6 }}>NEXORA</Text>
        <Text style={{ color: '#FFC21A', fontSize: 15, marginTop: 14, fontWeight: '500' }}>Connect  •  Recruit  •  Grow</Text>
        <Text style={{ color: '#8f98b3', fontSize: 12, marginTop: 6 }}>Where potential meets opportunity</Text>
      </View>
      <View style={{ position: 'absolute', bottom: 44, left: 28, right: 28 }}>
        <Btn title="Get Started" onPress={() => navigation.navigate('Role')} />
        <TouchableOpacity onPress={() => navigation.navigate('Login')} style={{ alignItems: 'center', padding: 16 }}>
          <Text style={{ color: '#fff', fontWeight: '700', fontSize: 16 }}>Login</Text>
        </TouchableOpacity>
      </View>
    </View>
  );
}

export function Login({ navigation }) {
  const { signIn, requestPasswordReset } = useApp();
  const { t } = useTheme();
  const forgot = async () => {
    if (!email) return Alert.alert('Enter your email', 'Type the email you signed up with, then tap Forgot password.');
    const r = await requestPasswordReset(email);
    if (!r.ok) Alert.alert('Failed', r.msg); else navigation.navigate('ResetPassword', { email });
  };
  const [email, setEmail] = useState(''); const [pw, setPw] = useState(''); const [busy, setBusy] = useState(false);
  const go = async () => {
    if (!email || !pw) return Alert.alert('Missing info', 'Enter your email and password.');
    setBusy(true); const r = await signIn(email, pw); setBusy(false);
    if (!r.ok) Alert.alert('Login failed', r.msg);
  };
  return (
    <Screen>
      <View style={{ alignItems: 'center', marginVertical: 20 }}><Logo size={80} /><Txt b s={22} style={{ letterSpacing: 3, marginTop: 6 }}>NEXORA</Txt></View>
      <Field label="Email" helper="The email you signed up with." placeholder="Email" autoCapitalize="none" keyboardType="email-address" value={email} onChangeText={setEmail} />
      <Field label="Password" helper="Forgot it? Use the link below." placeholder="Password" secureTextEntry value={pw} onChangeText={setPw} />
      <Btn title={busy ? 'Please wait...' : 'Login'} onPress={busy ? undefined : go} />
      <TouchableOpacity onPress={forgot} style={{ alignItems: 'center', padding: 12 }}>
        <Text style={{ color: t.chipx, fontWeight: '600' }}>Forgot password?</Text>
      </TouchableOpacity>
    </Screen>
  );
}

export function Role({ navigation }) {
  const [r, setR] = useState('engineer');
  const { t } = useTheme();
  const opts = [['engineer', 'Engineer', 'Find jobs & showcase your skills', 'construct'], ['hr', 'HR / Recruiter', 'Post jobs & find talent', 'briefcase'], ['other', 'Other', 'Explore the platform', 'person']];
  return (
    <Screen>
      <Txt b s={24} style={{ textAlign: 'center', marginTop: 10 }}>Select Account Type</Txt>
      <Txt m style={{ textAlign: 'center', marginBottom: 22, marginTop: 4 }}>Choose how you want to use NEXORA</Txt>
      {opts.map(([k, l, d, ic]) => (
        <Card key={k} onPress={() => setR(k)} style={{ borderColor: r === k ? t.y : t.bd, borderWidth: r === k ? 2 : 1, padding: 16 }}>
          <Row>
            <View style={{ width: 54, height: 54, borderRadius: 14, backgroundColor: r === k ? 'rgba(255,194,26,0.15)' : t.chip, alignItems: 'center', justifyContent: 'center', marginRight: 14 }}>
              <Ionicons name={ic} size={28} color={t.y} /></View>
            <View style={{ flex: 1 }}><Txt b s={16}>{l}</Txt><Txt m s={13} style={{ marginTop: 2 }}>{d}</Txt></View>
            <Ionicons name={r === k ? 'checkmark-circle' : 'radio-button-off'} size={24} color={r === k ? t.y : t.mut} /></Row>
        </Card>
      ))}
      <Btn title="Continue  →" onPress={() => navigation.navigate('Register', { role: r })} style={{ marginTop: 20 }} />
    </Screen>
  );
}

export function Register({ route }) {
  const [agreed, setAgreed] = useState(false);
  const { role } = route.params;
  const { signUp } = useApp();
  const [f, setF] = useState({ name: '', email: '', password: '', phone: '', city: '', title: '', exp: '', company: '', linkedin: '', dept: 'Electrical', currentCompany: '' });
  const set = (k) => (v) => setF((p) => ({ ...p, [k]: v }));
  const go = async () => {
    if (!f.name || !f.email || f.password.length < 6) return Alert.alert('Missing info', 'Name, email and a password of 6+ characters are required.');
    if (role === 'hr' && (!f.company || !f.linkedin)) return Alert.alert('Missing info', 'Company name and LinkedIn profile are required for HR accounts.');
    const meta = { role, name: f.name, phone: f.phone, dept: f.dept, title: f.title, city: f.city, exp: f.exp ? +f.exp : 0, company: f.company, linkedin: f.linkedin, current_company: f.currentCompany };
    const r = await signUp(f.email, f.password, meta);
    if (!r.ok) Alert.alert('Sign up failed', r.msg);
    else if (r.msg) Alert.alert('Almost there', r.msg);
  };
  return (
    <Screen>
      <Field label="Full name" helper="As it should appear to companies." placeholder="Full name" value={f.name} onChangeText={set('name')} />
      <Field label={role === 'hr' ? 'Official work email' : 'Email'} helper={role === 'hr' ? 'Use your company email, not a personal one.' : 'You will use it to log in.'} placeholder={role === 'hr' ? 'Official work email' : 'Email'} autoCapitalize="none" keyboardType="email-address" value={f.email} onChangeText={set('email')} />
      <Field label="Password" helper="6 characters or more." placeholder="Password" secureTextEntry value={f.password} onChangeText={set('password')} />
      <Field label="Phone" helper={role === 'hr' ? 'Your work phone.' : 'Companies see it only after you accept their request.'} placeholder="Phone" keyboardType="phone-pad" value={f.phone} onChangeText={set('phone')} />
      {role === 'engineer' && <>
        <Txt m style={{ marginBottom: 6 }}>Engineering department</Txt>
        <Chips>{DEPTS.map((d) => <Chip key={d} label={d} on={f.dept === d} onPress={() => set('dept')(d)} />)}</Chips>
        <Field label="Current job position" helper="Your title today, for example Site Engineer." placeholder="Current job position" value={f.title} onChangeText={set('title')} />
        <Field label="Current company" helper="Optional." placeholder="Current company" value={f.currentCompany} onChangeText={set('currentCompany')} />
        <Field label="City / Governorate" helper="Where you work or want to work." placeholder="City / Governorate" value={f.city} onChangeText={set('city')} />
        <Field label="Years of experience" helper="Numbers only." placeholder="Years of experience" keyboardType="numeric" value={f.exp} onChangeText={set('exp')} />
      </>}
      {role === 'hr' && <>
        <Field label="Company name" helper="The official name. The owner checks it." placeholder="Company name" value={f.company} onChangeText={set('company')} />
        <Field label="LinkedIn profile" helper="Your company page, for example linkedin.com/company/your-company." placeholder="LinkedIn profile" autoCapitalize="none" value={f.linkedin} onChangeText={set('linkedin')} />
        <Field label="Your job position" helper="For example HR Manager." placeholder="Your job position" value={f.title} onChangeText={set('title')} />
        <Txt m s={13}>HR accounts are reviewed by the owner before posting jobs.</Txt>
      </>}
      {role === 'other' && <Field label="Job title / purpose of use" helper="A few words, for example Student or Recruiter." placeholder="Job title / purpose of use" value={f.title} onChangeText={set('title')} />}
      <Chip label={agreed ? '✓ I agree to the Terms & Privacy Policy' : 'Tap to agree to the Terms & Privacy Policy'} on={agreed} onPress={() => setAgreed(!agreed)} />
      <Btn title="Create account" onPress={agreed ? go : () => Alert.alert('One step left', 'Please agree to the Terms & Privacy Policy first.')} />
    </Screen>
  );
}
