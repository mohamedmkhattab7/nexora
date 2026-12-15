import React from 'react';
import { View, Text, TouchableOpacity, TextInput, ScrollView, Image, ImageBackground } from 'react-native';
import { Ionicons } from '@expo/vector-icons';
import { useTheme } from './theme';
import { useApp } from './store';
import { Image as CachedImage } from 'expo-image';

const ART = {
  electrical: require('../assets/dept-electrical.jpg'), mechanical: require('../assets/dept-mechanical.jpg'),
  civil: require('../assets/dept-civil.jpg'), communications: require('../assets/dept-communications.jpg'),
  architecture: require('../assets/dept-architecture.jpg'), default: require('../assets/dept-default.jpg'),
};
export const deptArt = (d) => ART[(d || '').toLowerCase()] || ART.default;
export const LOGO = require('../assets/logo.png');
export const Logo = ({ size = 90 }) => <Image source={LOGO} style={{ width: size, height: size * 0.82 }} resizeMode="contain" />;

export const Screen = ({ children, scroll = true, pad = 16 }) => {
  const { t } = useTheme();
  return scroll
    ? <ScrollView keyboardShouldPersistTaps="handled" style={{ flex: 1, backgroundColor: t.bg }} contentContainerStyle={{ padding: pad, paddingBottom: 40 }}>{children}</ScrollView>
    : <View style={{ flex: 1, backgroundColor: t.bg, padding: pad }}>{children}</View>;
};
export const Txt = ({ children, b, m, s = 14, style, ...p }) => {
  const { t } = useTheme();
  return <Text {...p} style={[{ color: m ? t.mut : t.tx, fontSize: s, lineHeight: Math.round(s * 1.45), fontWeight: b ? '700' : '400' }, style]}>{children}</Text>;
};
export const SectionTitle = ({ children, style }) => <Txt b s={16} style={[{ marginTop: 18, marginBottom: 8 }, style]}>{children}</Txt>;
export const Loading = () => <Txt m>Loading...</Txt>;
export const Card = ({ children, style, onPress }) => {
  const { t } = useTheme();
  const C = onPress ? TouchableOpacity : View;
  return <C onPress={onPress} activeOpacity={0.85} style={[{ backgroundColor: t.card, borderColor: t.bd, borderWidth: 1, borderRadius: 16, padding: 12, marginBottom: 10 }, style]}>{children}</C>;
};
export const Btn = ({ title, onPress, outline, danger, style, small, icon, disabled }) => {
  const { t } = useTheme();
  return (
    <TouchableOpacity onPress={disabled ? undefined : onPress} disabled={disabled} activeOpacity={0.85} style={[{ opacity: disabled ? 0.5 : 1, backgroundColor: outline ? 'transparent' : danger ? t.err : t.y, borderColor: outline ? (danger ? t.err : t.dark ? t.y : t.bd) : 'transparent', borderWidth: 1, borderRadius: small ? 9 : 12, minHeight: small ? 44 : 46, paddingVertical: small ? 9 : 13, paddingHorizontal: small ? 16 : 12, alignItems: 'center', justifyContent: 'center', flexDirection: 'row', marginTop: small ? 0 : 8 }, style]}>
      {icon ? <Ionicons name={icon} size={16} color={outline ? (danger ? t.err : t.tx) : t.ink} style={{ marginRight: 6 }} /> : null}
      <Text style={{ color: outline ? (danger ? t.err : t.tx) : danger ? '#fff' : t.ink, fontWeight: '800', fontSize: small ? 13 : 15 }}>{title}</Text>
    </TouchableOpacity>
  );
};
export const Chip = ({ label, on, onPress, color }) => {
  const { t } = useTheme();
  return (
    <TouchableOpacity onPress={onPress} disabled={!onPress} hitSlop={{ top: 6, bottom: 6, left: 4, right: 4 }} style={{ backgroundColor: on ? t.y : t.chip, borderRadius: 8, paddingHorizontal: 10, paddingVertical: 7, minHeight: 36, justifyContent: 'center', marginRight: 6, marginBottom: 8 }}>
      <Text style={{ color: on ? t.ink : color || t.chipx, fontSize: 13, fontWeight: '600' }}>{label}</Text>
    </TouchableOpacity>
  );
};
export const Field = ({ label, helper, multiline, style, ...p }) => {
  const { t } = useTheme();
  return (
    <View>
      {!!label && <Text style={{ color: t.tx, fontSize: 13, fontWeight: '700', marginBottom: 4 }}>{label}</Text>}
      <TextInput placeholderTextColor={t.mut} multiline={multiline} {...p}
        style={[{ backgroundColor: t.card, color: t.tx, borderColor: t.bd, borderWidth: 1, borderRadius: 12, padding: 12,
          marginBottom: helper ? 2 : 10, minHeight: multiline ? 110 : 46, textAlignVertical: multiline ? 'top' : 'center' }, style]} />
      {!!helper && <Text style={{ color: t.mut, fontSize: 12, marginBottom: 10 }}>{helper}</Text>}
    </View>
  );
};
export const SearchBar = ({ value, onChangeText, placeholder }) => {
  const { t } = useTheme();
  return (
    <View style={{ flexDirection: 'row', alignItems: 'center', backgroundColor: t.card, borderColor: t.bd, borderWidth: 1, borderRadius: 14, paddingHorizontal: 12, marginBottom: 10 }}>
      <Ionicons name="search" size={18} color={t.mut} />
      <TextInput value={value} onChangeText={onChangeText} placeholder={placeholder} placeholderTextColor={t.mut} style={{ flex: 1, color: t.tx, padding: 11 }} />
    </View>
  );
};
export const HScroll = ({ children }) => <ScrollView horizontal showsHorizontalScrollIndicator={false} style={{ flexGrow: 0, marginBottom: 8 }}>{children}</ScrollView>;
export const Row = ({ children, style }) => <View style={[{ flexDirection: 'row', alignItems: 'center' }, style]}>{children}</View>;
export const Avatar = ({ name = '?', size = 42, uri }) => {
  const { t } = useTheme();
  if (uri) return <CachedImage source={{ uri }} cachePolicy="memory-disk" style={{ width: size, height: size, borderRadius: size / 2, marginRight: 10, backgroundColor: t.chip }} />;
  return <View style={{ width: size, height: size, borderRadius: size / 2, backgroundColor: t.y, alignItems: 'center', justifyContent: 'center', marginRight: 10 }}>
    <Text style={{ color: t.ink, fontWeight: '800', fontSize: size / 3 }}>{name.split(' ').map(w => w[0]).join('').slice(0, 2)}</Text></View>;
};
export const Verified = ({ on, size = 15 }) => { const { t } = useTheme(); return on ? <Ionicons name="checkmark-circle" size={size} color={t.blue} /> : null; };
export const Chips = ({ children }) => <View style={{ flexDirection: 'row', flexWrap: 'wrap' }}>{children}</View>;
export const Tabs = ({ items, value, onChange }) => {
  const { t } = useTheme();
  return (
    <ScrollView horizontal showsHorizontalScrollIndicator={false} style={{ flexGrow: 0, borderBottomWidth: 1, borderBottomColor: t.bd, marginBottom: 14 }}>
      {items.map((x) => (
        <TouchableOpacity key={x} onPress={() => onChange(x)} style={{ paddingVertical: 10, paddingHorizontal: 16, borderBottomWidth: 2, borderBottomColor: value === x ? t.y : 'transparent' }}>
          <Text style={{ color: value === x ? t.y : t.mut, fontWeight: '700' }}>{x}</Text>
        </TouchableOpacity>))}
    </ScrollView>
  );
};
export const Bell = ({ onPress, dot }) => {
  const { t } = useTheme();
  return <TouchableOpacity onPress={onPress}><Ionicons name="notifications-outline" size={26} color={t.tx} />
    {dot ? <View style={{ position: 'absolute', right: 0, top: 0, width: 10, height: 10, borderRadius: 5, backgroundColor: t.err }} /> : null}</TouchableOpacity>;
};
export const Banner = ({ icon = 'information-circle', title, body, action, onAction, tone }) => {
  const { t } = useTheme();
  return (
    <View style={{ backgroundColor: t.card, borderColor: tone === 'err' ? t.err : t.y, borderWidth: 1, borderRadius: 16, padding: 12, marginBottom: 10 }}>
      <Row style={{ alignItems: 'flex-start' }}>
        <Ionicons name={icon} size={22} color={tone === 'err' ? t.err : t.y} style={{ marginRight: 10, marginTop: 1 }} />
        <View style={{ flex: 1 }}>
          <Txt b s={14}>{title}</Txt>
          {!!body && <Txt m s={13} style={{ marginTop: 2 }}>{body}</Txt>}
          {!!action && <Btn small title={action} onPress={onAction} style={{ marginTop: 8, alignSelf: 'flex-start' }} />}
        </View>
      </Row>
    </View>
  );
};
export const Header = ({ title, right }) => (
  <Row style={{ justifyContent: 'space-between', marginBottom: 12, marginTop: 28 }}><Txt b s={24}>{title}</Txt>{right}</Row>
);
export { ImageBackground };

export const EmptyState = ({ icon = 'file-tray-outline', title, body, action, onAction }) => {
  const { t } = useTheme();
  return (
    <View style={{ alignItems: 'center', padding: 24 }}>
      <Ionicons name={icon} size={44} color={t.mut} />
      <Txt b s={16} style={{ marginTop: 8, textAlign: 'center' }}>{title}</Txt>
      {!!body && <Txt m s={13} style={{ marginTop: 4, textAlign: 'center' }}>{body}</Txt>}
      {!!action && <Btn small outline title={action} onPress={onAction} style={{ marginTop: 12 }} />}
    </View>
  );
};

// one place for "today / yesterday / N days ago" (local time, dates without a time are read as local midnight)
export const timeAgo = (d) => {
  if (!d) return '';
  const days = Math.floor((Date.now() - new Date(String(d).length === 10 ? d + 'T00:00:00' : d).getTime()) / 864e5);
  return days <= 0 ? 'today' : days === 1 ? 'yesterday' : `${days} days ago`;
};
// "11 Dec 2026" from a date or timestamp (dates without a time are read as local midnight)
export const fmtDate = (d) => {
  if (!d) return '';
  const x = new Date(String(d).length === 10 ? d + 'T00:00:00' : d);
  return isNaN(x) ? '' : x.toLocaleDateString('en-GB', { day: 'numeric', month: 'short', year: 'numeric' });
};
// a job is closed for applying once its expiry date has passed (the server checks this too)
export const isExpired = (j) => !!j?.expiresOn && j.expiresOn < new Date().toISOString().slice(0, 10);
// shows the load error with a retry button; renders nothing when all is well
export const LoadError = () => {
  const { loadError, reload } = useApp();
  const { t } = useTheme();
  if (!loadError) return null;
  return (
    <Card style={{ borderColor: t.err }}>
      <Txt b s={13}>{loadError}</Txt>
      <Btn small outline title="Try again" onPress={reload} />
    </Card>
  );
};
