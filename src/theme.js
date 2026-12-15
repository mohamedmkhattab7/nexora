import React, { createContext, useContext, useEffect, useState } from 'react';
import { useColorScheme } from 'react-native';
import AsyncStorage from '@react-native-async-storage/async-storage';

// mut and status colors are darker on light backgrounds so text stays readable (WCAG AA)
export const darkT = { dark: true, bg: '#0C101B', card: '#161C2C', tx: '#f4f6fb', mut: '#9aa3bf', bd: '#252D44', chip: '#1d2a47', chipx: '#6ea8ff', y: '#FFC21A', ok: '#22c55e', err: '#ef4444', blue: '#3b82f6', ink: '#1a1300', purple: '#a855f7' };
export const lightT = { ...darkT, dark: false, bg: '#f3f5fa', card: '#ffffff', tx: '#10162a', mut: '#4b5567', bd: '#d5dbe8', chip: '#e6efff', chipx: '#1d4ed8', y: '#FFC21A', ok: '#15803d', err: '#b91c1c', blue: '#1d4ed8', ink: '#1a1300', purple: '#7e22ce' };

const Ctx = createContext();
export function ThemeProvider({ children }) {
  const system = useColorScheme();           // follow the phone unless the user picked one
  const [pref, setPref] = useState(null);    // null = follow phone, true = dark, false = light
  useEffect(() => {
    AsyncStorage.getItem('nx_theme').then((v) => { if (v) setPref(v === 'dark'); }).catch(() => {});
  }, []);
  const dark = pref === null ? system !== 'light' : pref;
  const toggle = () => {
    const next = !dark;
    setPref(next);
    AsyncStorage.setItem('nx_theme', next ? 'dark' : 'light').catch(() => {});
  };
  return <Ctx.Provider value={{ t: dark ? darkT : lightT, toggle }}>{children}</Ctx.Provider>;
}
export const useTheme = () => useContext(Ctx);
