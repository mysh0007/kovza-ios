// Kovza backend integration test — node built-ins only.
// Boots server.js on a temp port + temp data dir, exercises the full
// account lifecycle, and verifies account deletion removes ALL user data.
// Run: node backend/test.mjs
import { spawn } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url));
const dataDir = fs.mkdtempSync(path.join(os.tmpdir(), 'kovza-test-'));
const PORT = 18000 + Math.floor(Math.random() * 2000);
const BASE = `http://127.0.0.1:${PORT}`;

const server = spawn(process.execPath, [path.join(here, 'server.js')], {
  env: {
    ...process.env,
    PORT: String(PORT),
    HOST: '127.0.0.1',
    KOVZA_DATA_DIR: dataDir,
    KOVZA_JWT_SECRET: 'test-secret-not-for-production',
    TMDB_TOKEN: '',
    PARTY_MAX_MEMBERS: '2',
    PARTY_MAX_STREAMS_PER_ROOM: '1',
    PARTY_MAX_STREAMS: '2',
  },
  stdio: ['ignore', 'pipe', 'pipe'],
});
let serverLog = '';
server.stdout.on('data', (d) => { serverLog += d; });
server.stderr.on('data', (d) => { serverLog += d; });

let passed = 0, failed = 0;
function check(name, condition, extra = '') {
  if (condition) { passed++; console.log(`  ✓ ${name}`); }
  else { failed++; console.log(`  ✗ ${name} ${extra}`); }
}
async function call(method, route, body, token) {
  const res = await fetch(BASE + route, {
    method,
    headers: {
      'Content-Type': 'application/json',
      ...(token ? { Authorization: `Bearer ${token}` } : {}),
    },
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  let json = null;
  try { json = await res.json(); } catch { /* empty */ }
  return { status: res.status, json };
}
async function openSse(route, token) {
  const controller = new AbortController();
  const timeout = setTimeout(() => controller.abort(), 30_000);
  const res = await fetch(BASE + route, {
    headers: { Authorization: `Bearer ${token}`, Accept: 'text/event-stream' },
    signal: controller.signal,
  });
  const reader = res.body.getReader();
  const decoder = new TextDecoder();
  let buffer = '';
  return {
    status: res.status,
    async nextFrame() {
      while (true) {
        const boundary = buffer.indexOf('\n\n');
        if (boundary >= 0) {
          const frame = buffer.slice(0, boundary);
          buffer = buffer.slice(boundary + 2);
          return frame;
        }
        const { value, done } = await reader.read();
        if (done) return buffer;
        buffer += decoder.decode(value, { stream: true });
      }
    },
    async close() {
      clearTimeout(timeout);
      controller.abort();
      await reader.cancel().catch(() => {});
    },
  };
}
async function waitForSseCapacity(route, token) {
  for (let attempt = 0; attempt < 20; attempt++) {
    const controller = new AbortController();
    const response = await fetch(BASE + route, {
      headers: { Authorization: `Bearer ${token}`, Accept: 'text/event-stream' },
      signal: controller.signal,
    });
    if (response.status === 200) {
      const reader = response.body.getReader();
      try { await reader.read(); }
      finally {
        controller.abort();
        await reader.cancel().catch(() => {});
      }
      return true;
    }
    await response.body?.cancel().catch(() => {});
    if (response.status !== 503) return false;
    await new Promise((resolve) => setTimeout(resolve, 50));
  }
  return false;
}
async function waitForHealth() {
  for (let i = 0; i < 50; i++) {
    try {
      const r = await fetch(BASE + '/health');
      if (r.ok) return true;
    } catch { /* not up yet */ }
    await new Promise((r) => setTimeout(r, 200));
  }
  return false;
}

try {
  console.log(`Kovza backend test — port ${PORT}, data ${dataDir}`);
  check('server boots and /health responds', await waitForHealth(), serverLog);

  const email = `test-${Date.now()}@example.com`;
  const password = 'correct-horse-battery';

  // Register: must be 201 WITH token (app must accept 201, not only 200)
  const reg = await call('POST', '/auth/register', { name: 'مختبر', email, password });
  check('register returns 201', reg.status === 201, `got ${reg.status}`);
  check('register returns token', typeof reg.json?.token === 'string' && reg.json.token.length > 10);
  check('register creates default profile', !!reg.json?.profile?.id);
  check('register profiles contains the matching default profile',
    Array.isArray(reg.json?.profiles) && reg.json.profiles.length === 1 &&
    reg.json.profiles[0].id === reg.json.profile.id &&
    JSON.stringify(reg.json.profiles[0]) === JSON.stringify(reg.json.profile));
  const token = reg.json.token;
  const userId = reg.json.user.id;
  const defaultProfileId = reg.json.profile.id;

  // Login (second device simulation)
  const login = await call('POST', '/auth/login', { email, password });
  check('login returns 200 with token', login.status === 200 && !!login.json?.token);
  check('login returns profiles', Array.isArray(login.json?.profiles) && login.json.profiles.length === 1);

  // Create profile via POST (not PUT)
  const prof = await call('POST', '/profiles', { name: 'أطفال', color: '#F2C98A', isKids: true }, token);
  check('POST /profiles returns 201', prof.status === 201, `got ${prof.status}`);
  const kidsProfileId = prof.json?.profile?.id;

  // Library sync
  const libPut = await call('PUT', '/library',
    { profileId: defaultProfileId, items: ['tmdb:movie:550', 'tmdb:tv:1399'] }, token);
  check('PUT /library ok', libPut.status === 200 && libPut.json.items.length === 2);
  const libGet = await call('GET', `/library?profileId=${defaultProfileId}`, undefined, token);
  check('GET /library returns synced items',
    libGet.status === 200 && libGet.json.items.includes('tmdb:movie:550'));

  // Progress sync
  const progPut = await call('PUT', '/progress', {
    profileId: defaultProfileId,
    progress: [{ itemId: 'tmdb:tv:1399', episodeId: 's01e03', positionSeconds: 1420, durationSeconds: 2700 }],
  }, token);
  check('PUT /progress ok with computed percent',
    progPut.status === 200 && Math.abs(progPut.json.progress[0].percent - 52.59) < 0.01,
    JSON.stringify(progPut.json));
  const progGet = await call('GET', `/progress?profileId=${defaultProfileId}`, undefined, token);
  check('GET /progress returns record',
    progGet.status === 200 && progGet.json.progress.length === 1 &&
    progGet.json.progress[0].episodeId === 's01e03');

  // Addons sync
  const addPut = await call('PUT', '/addons', { addons: ['addon-a'] }, token);
  check('PUT /addons accepts legacy string IDs',
    addPut.status === 200 && JSON.stringify(addPut.json?.addons) === JSON.stringify(['addon-a']));
  const legacyAddGet = await call('GET', '/addons', undefined, token);
  check('GET /addons preserves the legacy string[] response shape',
    legacyAddGet.status === 200 && JSON.stringify(legacyAddGet.json?.addons) === JSON.stringify(['addon-a']));

  const syncedAddon = {
    id: 'addon-catalog', name: 'Catalog Example',
    manifestURL: 'https://addons.example.org/manifest.json', enabled: false,
    ignoredClientField: 'must not be stored',
  };
  const objectAddPut = await call('PUT', '/addons', { addons: [syncedAddon] }, token);
  check('PUT /addons stores structured sync records and strips extra fields',
    objectAddPut.status === 200 && objectAddPut.json?.addons?.length === 1 &&
    JSON.stringify(objectAddPut.json.addons[0]) === JSON.stringify({
      id: syncedAddon.id, name: syncedAddon.name,
      manifestURL: syncedAddon.manifestURL, enabled: false,
    }));
  const objectAddGet = await call('GET', '/addons', undefined, token);
  check('GET /addons returns the same structured records stored',
    objectAddGet.status === 200 &&
    JSON.stringify(objectAddGet.json?.addons) === JSON.stringify(objectAddPut.json?.addons));
  const unsafeAddon = await call('PUT', '/addons', { addons: [{
    id: 'unsafe', name: 'Unsafe', manifestURL: 'http://addons.example.org/manifest.json', enabled: true,
  }] }, token);
  check('PUT /addons rejects non-HTTPS manifest URLs', unsafeAddon.status === 400);
  const tooLongAddonName = await call('PUT', '/addons', { addons: [{
    id: 'too-long', name: 'n'.repeat(101),
    manifestURL: 'https://addons.example.org/manifest.json', enabled: true,
  }] }, token);
  check('PUT /addons rejects text beyond the configured length limit', tooLongAddonName.status === 400);
  const tooLongLegacyId = await call('PUT', '/addons', { addons: ['x'.repeat(201)] }, token);
  check('PUT /addons applies the existing 200-character limit to legacy IDs', tooLongLegacyId.status === 400);

  // Party room owned by user (must be removed on account deletion)
  const party = await call('POST', '/party', { itemId: 'tmdb:movie:550', title: 'Fight Club' }, token);
  check('POST /party returns 201', party.status === 201);
  const partyCode = party.json?.room?.code;
  check('created party stores a title and canonical item identifier',
    party.json?.room?.title === 'Fight Club' && party.json?.room?.itemId === 'tmdb:movie:550');
  check('created room has host as its only member',
    JSON.stringify(party.json?.room?.members) === JSON.stringify(['مختبر']));
  check('server marks the creating user as host', party.json?.room?.isHost === true);
  const unsafeParty = await call('POST', '/party', { title: 'رابط', itemId: 'https://stream.example/video' }, token);
  check('party creation rejects stream URLs', unsafeParty.status === 400);
  const unsafePartyTitle = await call('POST', '/party', { title: 'https://stream.example/video' }, token);
  check('party creation rejects URLs in the room title', unsafePartyTitle.status === 400);
  const emptyParty = await call('POST', '/party', {}, token);
  check('POST /party allows an empty room with the default title',
    emptyParty.status === 201 && emptyParty.json?.room?.title === 'غرفة مشاهدة' &&
    emptyParty.json?.room?.itemId === '' && emptyParty.json?.room?.stateRevision === 0);
  check('public room does not include the private messages array',
    !Object.hasOwn(emptyParty.json?.room || {}, 'messages') && emptyParty.json?.room?.messageCount === 0);

  const memberReg = await call('POST', '/auth/register', {
    name: 'ضيف', email: `party-member-${Date.now()}@example.com`, password,
  });
  const memberToken = memberReg.json?.token;
  const joined = await call('PUT', `/party/${partyCode}`, { join: true }, memberToken);
  check('PUT /party/{code} joins a non-host member', joined.status === 200 &&
    joined.json?.room?.members.includes('ضيف') && joined.json?.room?.isHost === false);
  const extraMemberReg = await call('POST', '/auth/register', {
    name: 'عضو إضافي', email: `party-overflow-${Date.now()}@example.com`, password,
  });
  const overflowJoin = await call('PUT', `/party/${partyCode}`, { join: true }, extraMemberReg.json?.token);
  check('room rejects members beyond configured capacity', overflowJoin.status === 409);
  const joinedAgain = await call('PUT', `/party/${partyCode}`, { join: true }, memberToken);
  check('joining the same room twice does not duplicate the member',
    joinedAgain.status === 200 && joinedAgain.json?.room?.members.filter((name) => name === 'ضيف').length === 1);
  const liveSse = await openSse(`/party/${partyCode}/events`, memberToken);
  const liveInitialFrame = await liveSse.nextFrame();
  check('persistent SSE connection receives its initial room frame', liveSse.status === 200 && liveInitialFrame.includes('event: room'));
  const perRoomSseLimit = await call('GET', `/party/${partyCode}/events`, undefined, memberToken);
  check('room rejects SSE connections beyond its configured capacity', perRoomSseLimit.status === 503);
  const secondRoomSse = await openSse(`/party/${emptyParty.json?.room?.code}/events`, token);
  const secondRoomInitial = await secondRoomSse.nextFrame();
  check('another room may open a connection within the global SSE capacity', secondRoomSse.status === 200 && secondRoomInitial.includes('event: room'));
  const globalLimitRoom = await call('POST', '/party', { title: 'غرفة اختبار الحد العام' }, token);
  const globalSseLimit = await call('GET', `/party/${globalLimitRoom.json?.room?.code}/events`, undefined, token);
  check('server rejects SSE connections beyond global capacity', globalSseLimit.status === 503);
  await call('DELETE', `/party/${globalLimitRoom.json?.room?.code}`, undefined, token);
  const sseUnauthorized = await call('GET', `/party/${partyCode}/events`);
  check('SSE requires authentication', sseUnauthorized.status === 401);
  const chatNonMemberGet = await call('GET', `/party/${emptyParty.json?.room?.code}/chat`, undefined, memberToken);
  check('chat history requires room membership', chatNonMemberGet.status === 403);
  const chatNonMemberPost = await call('POST', `/party/${emptyParty.json?.room?.code}/chat`, { text: 'لا' }, memberToken);
  check('posting chat requires room membership', chatNonMemberPost.status === 403);
  const blankChat = await call('POST', `/party/${partyCode}/chat`, { text: '   ' }, memberToken);
  check('chat rejects blank text after trimming', blankChat.status === 400);
  const longChat = await call('POST', `/party/${partyCode}/chat`, { text: 'x'.repeat(501) }, memberToken);
  check('chat rejects messages over 500 characters', longChat.status === 400);
  const sentChat = await call('POST', `/party/${partyCode}/chat`, { text: '  مرحبًا  ' }, memberToken);
  check('chat trims text and returns the saved message', sentChat.status === 201 &&
    sentChat.json?.message?.text === 'مرحبًا' && sentChat.json?.message?.userId === memberReg.json?.user?.id);
  const liveChatFrame = await liveSse.nextFrame();
  check('SSE broadcasts new chat messages to connected room members',
    liveChatFrame.includes('event: chat') && liveChatFrame.includes('مرحبًا'));
  const chatHistory = await call('GET', `/party/${partyCode}/chat?after=0`, undefined, memberToken);
  check('chat history returns cursor and messages', chatHistory.status === 200 &&
    chatHistory.json?.messages?.length === 1 && chatHistory.json?.messages[0]?.id === 1 &&
    chatHistory.json?.cursor === 1 && !!chatHistory.json?.messages[0]?.sentAt);
  const guestRename = await call('PUT', `/party/${partyCode}`, { title: 'تغيير غير مصرح' }, memberToken);
  check('only host may update room title or item', guestRename.status === 403);
  const hostUpdate = await call('PUT', `/party/${partyCode}`,
    { title: 'عنوان محدّث', itemId: 'tmdb:tv:1399', episodeSeason: 2, episodeNumber: 3 }, token);
  check('host may update room title and item id', hostUpdate.status === 200 &&
    hostUpdate.json?.room?.title === 'عنوان محدّث' && hostUpdate.json?.room?.itemId === 'tmdb:tv:1399' &&
    hostUpdate.json?.room?.episodeSeason === 2 && hostUpdate.json?.room?.episodeNumber === 3);
  const roomUpdateFrame = await liveSse.nextFrame();
  check('SSE broadcasts selected item and episode metadata',
    roomUpdateFrame.includes('event: room') && roomUpdateFrame.includes('"episodeSeason":2'));
  check('content updates increment revision and update state timestamps',
    hostUpdate.json?.room?.stateRevision === 1 && !!hostUpdate.json?.room?.stateUpdatedAt &&
    !!hostUpdate.json?.room?.updatedAt);
  const memberPlayback = await call('PUT', `/party/${partyCode}`,
    { positionSeconds: 87.5, playing: true }, memberToken);
  check('non-host member cannot override authoritative playback state', memberPlayback.status === 403);
  const hostPlayback = await call('PUT', `/party/${partyCode}`,
    { positionSeconds: 87.5, playing: true }, token);
  check('host playback update increments state revision',
    hostPlayback.status === 200 && hostPlayback.json?.room?.positionSeconds === 87.5 &&
    hostPlayback.json?.room?.playing === true && hostPlayback.json?.room?.stateRevision === 2 &&
    !!hostPlayback.json?.room?.stateUpdatedAt);
  const playbackUpdateFrame = await liveSse.nextFrame();
  check('SSE broadcasts authoritative playback position and state',
    playbackUpdateFrame.includes('event: room') && playbackUpdateFrame.includes('"positionSeconds":87.5') &&
    playbackUpdateFrame.includes('"playing":true'));
  await liveSse.close();
  await secondRoomSse.close();
  check('closing SSE connections releases room capacity',
    await waitForSseCapacity(`/party/${partyCode}/events`, memberToken));
  const invalidEpisode = await call('PUT', `/party/${partyCode}`,
    { episodeSeason: 0, episodeNumber: 3 }, token);
  check('host update rejects invalid season or episode numbers', invalidEpisode.status === 400);
  const chatAfter = await call('GET', `/party/${partyCode}/chat?after=1`, undefined, memberToken);
  check('chat after cursor returns no duplicate messages', chatAfter.status === 200 &&
    chatAfter.json?.messages?.length === 0 && chatAfter.json?.cursor === 1);
  const guestStreamUpdate = await call('PUT', `/party/${partyCode}`,
    { itemId: 'https://stream.example/video' }, token);
  check('room item update rejects stream URLs', guestStreamUpdate.status === 400);
  const left = await call('DELETE', `/party/${partyCode}`, undefined, memberToken);
  check('DELETE /party/{code} lets a member leave without closing',
    left.status === 200 && left.json?.left === true && !left.json?.room?.members.includes('ضيف'));
  const notMember = await call('DELETE', `/party/${partyCode}`, undefined, memberToken);
  check('room leave rejects a user who is no longer a member', notMember.status === 403);
  const leftFetch = await call('GET', `/party/${partyCode}`, undefined, memberToken);
  check('room polling is denied after leaving', leftFetch.status === 403);

  const closeRoom = await call('POST', '/party', { title: 'غرفة للإغلاق' }, token);
  const closeCode = closeRoom.json?.room?.code;
  const closed = await call('DELETE', `/party/${closeCode}`, undefined, token);
  check('host DELETE closes and removes the room', closed.status === 200 && closed.json?.closed === true);
  const closedFetch = await call('GET', `/party/${closeCode}`, undefined, token);
  check('closed room cannot be fetched', closedFetch.status === 404);

  // SSRF: private addon host must be rejected
  const ssrf = await call('POST', '/addons/aggregate',
    { manifestUrl: 'https://127.0.0.1/manifest.json', resource: 'stream', type: 'movie', id: 'tt0137523' }, token);
  check('aggregator rejects private IP host', ssrf.status === 400, `got ${ssrf.status}`);
  const ssrfHttp = await call('POST', '/addons/aggregate',
    { manifestUrl: 'http://example.com/manifest.json', resource: 'stream', type: 'movie', id: 'tt0137523' }, token);
  check('aggregator rejects plain http', ssrfHttp.status === 400, `got ${ssrfHttp.status}`);

  // TMDB public routes exist (501 without token in test env, not 404/401)
  const season = await call('GET', '/tmdb/season?id=1399&season=1');
  check('GET /tmdb/season is public route (501 no token)', season.status === 501, `got ${season.status}`);
  const details = await call('GET', '/tmdb/details?type=tv&id=1399');
  check('GET /tmdb/details is public route (501 no token)', details.status === 501, `got ${details.status}`);

  // Delete account
  const del = await call('DELETE', '/me', undefined, token);
  check('DELETE /me returns 200', del.status === 200 && del.json?.deleted === true);

  const loginAfter = await call('POST', '/auth/login', { email, password });
  check('login fails after deletion', loginAfter.status === 401, `got ${loginAfter.status}`);

  const meAfter = await call('GET', '/me', undefined, token);
  check('old token rejected after deletion', meAfter.status === 401, `got ${meAfter.status}`);

  // Data actually gone from db.json (library/progress/addons keyed by user id)
  const db = JSON.parse(fs.readFileSync(path.join(dataDir, 'db.json'), 'utf8'));
  check('user removed from db', !db.users.some((u) => u.id === userId));
  check('profiles removed from db', !db.profiles.some((p) => p.userId === userId));
  check('library[userId] removed', !(userId in db.library));
  check('progress[userId] removed', !(userId in db.progress));
  check('addons[userId] removed', !(userId in db.addons));
  check('no orphan profile-keyed data',
    !(defaultProfileId in db.library) && !(kidsProfileId in db.progress));

  // Party room gone: a fresh user cannot fetch it
  const reg2 = await call('POST', '/auth/register',
    { name: 'ثانٍ', email: `test2-${Date.now()}@example.com`, password });
  const partyAfter = await call('GET', `/party/${partyCode}`, undefined, reg2.json.token);
  check('party room removed after host deletion', partyAfter.status === 404, `got ${partyAfter.status}`);
} catch (err) {
  failed++;
  console.error('Test crashed:', err);
  console.error('Server log:', serverLog);
} finally {
  const serverExited = () => server.exitCode !== null || server.signalCode !== null;
  if (!serverExited()) {
    let shutdownTimer;
    const exited = new Promise((resolve) => server.once('exit', resolve));
    server.kill('SIGTERM');
    await Promise.race([exited, new Promise((resolve) => { shutdownTimer = setTimeout(resolve, 2000); })]);
    if (shutdownTimer) clearTimeout(shutdownTimer);
    if (!serverExited()) {
      const forceExited = new Promise((resolve) => server.once('exit', resolve));
      server.kill('SIGKILL');
      await forceExited;
    }
  }
  fs.rmSync(dataDir, { recursive: true, force: true });
  console.log(`\n${passed} passed, ${failed} failed`);
  process.exit(failed ? 1 : 0);
}
