// Expo config plugin: signs the release build with a FIXED key, so every update installs over the previous one.
// Key source (set by the GitHub workflow): NEXORA_KEYSTORE / NEXORA_STORE_PASSWORD / NEXORA_KEY_ALIAS / NEXORA_KEY_PASSWORD.
// Without them it falls back to keystore/debug.keystore (committed in the repo, also a fixed key).
const { withAppBuildGradle } = require('@expo/config-plugins');

module.exports = function withSigning(config) {
  return withAppBuildGradle(config, (cfg) => {
    let g = cfg.modResults.contents;
    if (g.includes('signingConfigs.nexora')) return cfg; // already patched
    const cfgBlock = `signingConfigs {
        nexora {
            storeFile file(System.getenv('NEXORA_KEYSTORE') ?: 'debug.keystore')
            storePassword System.getenv('NEXORA_STORE_PASSWORD') ?: 'android'
            keyAlias System.getenv('NEXORA_KEY_ALIAS') ?: 'androiddebugkey'
            keyPassword System.getenv('NEXORA_KEY_PASSWORD') ?: 'android'
        }`;
    if (!/signingConfigs\s*\{/.test(g)) throw new Error('withSigning: signingConfigs block not found in app/build.gradle');
    g = g.replace(/signingConfigs\s*\{/, cfgBlock);
    const re = /(buildTypes\s*\{[\s\S]*?release\s*\{[\s\S]*?)signingConfig signingConfigs\.debug/;
    if (!re.test(g)) throw new Error('withSigning: release signingConfig line not found in app/build.gradle');
    g = g.replace(re, '$1signingConfig signingConfigs.nexora');
    cfg.modResults.contents = g;
    return cfg;
  });
};
