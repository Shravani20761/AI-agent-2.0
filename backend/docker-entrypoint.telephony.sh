#!/bin/sh
set -e

# ── 1. Migrate ────────────────────────────────────────────────────────────────
# deploy applies all pending migrations; safe to run on every start because
# it is a no-op when the schema is already current.
echo "[db] Running Prisma migrations..."
npx prisma migrate deploy
echo "[db] Migrations done."

# ── 2. Base seed — admin user + courses + batches ─────────────────────────────
# seed.js uses upsert everywhere so re-running is safe.
echo "[db] Running base seed..."
node prisma/seed.js

# ── 3. Demo data seed — student Rohit + timetable + FAQs ─────────────────────
# seed_support_demo.mjs uses findFirst/upsert guards; timetable is wiped and
# reseeded each run (reference data, safe to overwrite).
echo "[db] Running demo data seed..."
node prisma/seed_support_demo.mjs

# ── 4. Start server ───────────────────────────────────────────────────────────
echo "[server] Starting backend..."
exec node src/index.js
