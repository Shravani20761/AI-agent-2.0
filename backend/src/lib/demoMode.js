import prisma from './prisma.js';

/** In-memory demo selection. It does not change the CRM voice widget or Dograh dialer. */
let activeMode = 'GEMINI_LIVE';

export function getActiveMode() {
  return activeMode;
}

export function setActiveMode(mode) {
  activeMode = mode;
  persistModeToDb(mode).catch(() => {});
  return activeMode;
}

async function persistModeToDb(mode) {
  try {
    await prisma.$executeRaw`
      INSERT INTO demo_settings (key, value, updated_at)
      VALUES ('sip_mode', ${mode}, now())
      ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value, updated_at = now()
    `;
  } catch (e) {
    console.error('[demoMode] persist failed:', e.message);
  }
}

export async function initModeFromDb() {
  try {
    await prisma.$executeRaw`
      CREATE TABLE IF NOT EXISTS demo_settings (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL,
        updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
      )
    `;
    const rows = await prisma.$queryRaw`SELECT value FROM demo_settings WHERE key = 'sip_mode'`;
    if (rows.length > 0) {
      activeMode = rows[0].value;
      console.log(`[demoMode] Loaded SIP mode from DB: ${activeMode}`);
    }
  } catch (e) {
    console.error('[demoMode] init from DB failed:', e.message);
  }
}
