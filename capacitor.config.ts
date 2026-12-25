import type { CapacitorConfig } from "@capacitor/cli";

const config: CapacitorConfig = {
  appId: "vn.chogame.app",
  appName: "CHỢGAME",
  webDir: "dist",
  server: {
    // Keep the standard secure local WebView origin. The Google OAuth callback
    // uses the separate custom URL scheme documented in NATIVE-APP-SETUP.md.
    androidScheme: "https"
  }
};

export default config;
