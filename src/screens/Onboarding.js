import React, { useRef, useState } from 'react';
import { View, ScrollView, useWindowDimensions, TouchableOpacity } from 'react-native';
import { Ionicons } from '@expo/vector-icons';
import { Txt, Btn, Logo } from '../ui';
import { useTheme } from '../theme';

const SLIDES = [
  { icon: 'briefcase-outline', title: 'Find engineering jobs that fit you',
    body: 'Jobs are matched to your skills and department. Save a search and get notified when a matching job is approved.' },
  { icon: 'person-circle-outline', title: 'Build your professional profile',
    body: 'Add your experience, education, skills, portfolio and CV. Choose what companies can see: your CV, your contact details, or nothing.' },
  { icon: 'business-outline', title: 'Hire engineers faster',
    body: 'Companies are verified before they post. Review applicants with their CV from the time they applied, and reach out by phone, email or WhatsApp.' },
];

// Shown once on first launch. The flag is saved on the device by App.js.
export function Onboarding({ onDone }) {
  const { t } = useTheme();
  const { width } = useWindowDimensions();
  const scroller = useRef(null);
  const [index, setIndex] = useState(0);
  const last = index === SLIDES.length - 1;
  const goTo = (i) => {
    scroller.current?.scrollTo({ x: i * width, animated: true });
    setIndex(i);
  };
  return (
    <View style={{ flex: 1, backgroundColor: t.bg, paddingTop: 60, paddingBottom: 30 }}>
      <View style={{ alignItems: 'center' }}><Logo size={60} /></View>
      <ScrollView ref={scroller} horizontal pagingEnabled showsHorizontalScrollIndicator={false}
        onMomentumScrollEnd={(e) => setIndex(Math.round(e.nativeEvent.contentOffset.x / width))}
        style={{ flex: 1, marginTop: 24 }}>
        {SLIDES.map((s) => (
          <View key={s.title} style={{ width, paddingHorizontal: 32, justifyContent: 'center' }}>
            <View style={{ alignItems: 'center', marginBottom: 24 }}>
              <View style={{ width: 120, height: 120, borderRadius: 60, backgroundColor: t.card, alignItems: 'center', justifyContent: 'center', borderWidth: 1, borderColor: t.y }}>
                <Ionicons name={s.icon} size={56} color={t.y} />
              </View>
            </View>
            <Txt b s={22} style={{ textAlign: 'center' }}>{s.title}</Txt>
            <Txt m s={15} style={{ textAlign: 'center', marginTop: 12, lineHeight: 22 }}>{s.body}</Txt>
          </View>
        ))}
      </ScrollView>
      <View style={{ flexDirection: 'row', justifyContent: 'center', marginVertical: 16 }}>
        {SLIDES.map((_, i) => (
          <TouchableOpacity key={i} onPress={() => goTo(i)}>
            <View style={{ width: i === index ? 22 : 8, height: 8, borderRadius: 4, marginHorizontal: 4,
              backgroundColor: i === index ? t.y : t.bd }} />
          </TouchableOpacity>
        ))}
      </View>
      <View style={{ paddingHorizontal: 24 }}>
        <Btn title={last ? 'Get started' : 'Next'} onPress={() => (last ? onDone() : goTo(index + 1))} />
        {!last && <TouchableOpacity onPress={onDone} style={{ alignItems: 'center', padding: 12 }}>
          <Txt m>Skip</Txt>
        </TouchableOpacity>}
      </View>
    </View>
  );
}
