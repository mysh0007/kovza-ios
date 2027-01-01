'use strict';
/**
 * Kovza Backend — Node.js built-ins only (http, crypto, fs, path, url).
 * Auth + profiles + library + detailed progress + addons.
 * Storage: data/db.json with atomic writes.
 */
const http = require('http');
const crypto = require('crypto');
const fs = require('fs');
const path = require('path');
const { URL } = require('url');
const dns = require('dns').promises;
const net = require('net');

const PORT = parseInt(process.env.PORT || '8080', 10);
const HOST = process.env.HOST || '0.0.0.0';
const DATA_DIR = process.env.KOVZA_DATA_DIR || path.join(__dirname, 'data');
const DB_FILE = path.join(DATA_DIR, 'db.json');
const BODY_LIMIT = 256 * 1024; // 256 KB
const TOKEN_TTL_SECONDS = 30 * 24 * 60 * 60; // 30 days
const MAX_PROFILES = 5;

let JWT_SECRET = process.env.KOVZA_JWT_SECRET || process.env.JWT_SECRET || '';
if (!JWT_SECRET) {
  if (process.env.NODE_ENV === 'production') {
    console.error('KOVZA_JWT_SECRET مطلوب في بيئة الإنتاج. أوقف التشغيل.');
    process.exit(1);
  }
  JWT_SECRET = 'kovza-dev-secret-change-me';
  console.warn('تحذير: KOVZA_JWT_SECRET غير مضبوط، يُستخدم سر تطوير مؤقت.');
}

// ---------- Storage ----------
function emptyDb() {
  return { users: [], profiles: [], library: {}, progress: {}, addons: {} };
}
function loadDb() {
  try {
    const raw = fs.readFileSync(DB_FILE, 'utf8');
    const db = JSON.parse(raw);
    return { ...emptyDb(), ...db };
  } catch {
    return emptyDb();
  }
}
let db = loadDb();
const addonCache = new Map();
const partyRooms = new Map();
function saveDb() {
  fs.mkdirSync(DATA_DIR, { recursive: true });
  const tmp = DB_FILE + '.tmp-' + process.pid;
  fs.writeFileSync(tmp, JSON.stringify(db, null, 2));
  fs.renameSync(tmp, DB_FILE); // atomic on same filesystem
}

// ---------- Crypto: scrypt passwords + HS256 JWT ----------
function hashPassword(password) {
  const salt = crypto.randomBytes(16).toString('hex');
  const hash = crypto.scryptSync(password, salt, 64).toString('hex');
  return { salt, hash };
}
function verifyPassword(password, salt, expectedHex) {
  const actual = crypto.scryptSync(password, salt, 64);
  const expected = Buffer.from(expectedHex, 'hex');
  return actual.length === expected.length && crypto.timingSafeEqual(actual, expected);
}
const b64url = (buf) => Buffer.from(buf).toString('base64url');
function signToken(user) {
  const now = Math.floor(Date.now() / 1000);
  const header = b64url(JSON.stringify({ alg: 'HS256', typ: 'JWT' }));
  const payload = b64url(JSON.stringify({
    sub: user.id, email: user.email, name: user.name,
    iat: now, exp: now + TOKEN_TTL_SECONDS,
  }));
  const sig = crypto.createHmac('sha256', JWT_SECRET)
    .update(`${header}.${payload}`).digest('base64url');
  return `${header}.${payload}.${sig}`;
}
function verifyToken(token) {
  const parts = String(token || '').split('.');
  if (parts.length !== 3) return null;
  const [header, payload, sig] = parts;
  const expected = crypto.createHmac('sha256', JWT_SECRET)
    .update(`${header}.${payload}`).digest('base64url');
  const a = Buffer.from(sig), b = Buffer.from(expected);
  if (a.length !== b.length || !crypto.timingSafeEqual(a, b)) return null;
  let data;
  try { data = JSON.parse(Buffer.from(payload, 'base64url').toString('utf8')); }
  catch { return null; }
  if (!data.exp || data.exp < Math.floor(Date.now() / 1000)) return null;
  return data;
}

// ---------- Helpers ----------
const id = () => crypto.randomUUID();
const nowIso = () => new Date().toISOString();
const publicUser = (u) => ({ id: u.id, name: u.name, email: u.email, createdAt: u.createdAt });
const publicProfile = (p) => ({
  id: p.id, name: p.name, color: p.color, isKids: !!p.isKids, createdAt: p.createdAt,
});
const profilesOf = (userId) => db.profiles.filter((p) => p.userId === userId);

function send(res, status, obj) {
  const body = JSON.stringify(obj);
  res.writeHead(status, {
    'Content-Type': 'application/json; charset=utf-8',
    'Content-Length': Buffer.byteLength(body),
    'Access-Control-Allow-Origin': '*',
    'Access-Control-Allow-Headers': 'Content-Type, Authorization',
    'Access-Control-Allow-Methods': 'GET, POST, PUT, PATCH, DELETE, OPTIONS',
  });
  res.end(body);
}
const fail = (res, status, message) => send(res, status, { error: message });

function readBody(req) {
  return new Promise((resolve, reject) => {
    let size = 0; const chunks = [];
    req.on('data', (c) => {
      size += c.length;
      if (size > BODY_LIMIT) { reject(Object.assign(new Error('حجم الطلب أكبر من الحد المسموح'), { status: 413 })); req.destroy(); return; }
      chunks.push(c);
    });
    req.on('end', () => {
      if (!chunks.length) return resolve({});
      try { resolve(JSON.parse(Buffer.concat(chunks).toString('utf8'))); }
      catch { reject(Object.assign(new Error('جسم الطلب ليس JSON صالحًا'), { status: 400 })); }
    });
    req.on('error', reject);
  });
}

function requireAuth(req, res) {
  const header = req.headers.authorization || '';
  const token = header.startsWith('Bearer ') ? header.slice(7) : '';
  const payload = verifyToken(token);
  if (!payload) { fail(res, 401, 'غير مصرّح. سجّل الدخول أولًا.'); return null; }
  const user = db.users.find((u) => u.id === payload.sub);
  if (!user) { fail(res, 401, 'الحساب غير موجود.'); return null; }
  return user;
}

// Simple in-memory rate limit for auth endpoints: 30 attempts / 15 min / IP.
const authAttempts = new Map();
function rateLimited(req) {
  const key = req.socket.remoteAddress || 'unknown';
  const now = Date.now();
  const list = (authAttempts.get(key) || []).filter((t) => now - t < 15 * 60 * 1000);
  list.push(now); authAttempts.set(key, list);
  return list.length > 30;
}

const isEmail = (s) => typeof s === 'string' && /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(s) && s.length <= 254;
const cleanStr = (s, max) => (typeof s === 'string' ? s.trim().slice(0, max) : '');

function resolveProfile(user, profileId, res) {
  const mine = profilesOf(user.id);
  if (!profileId) return mine[0] || null;
  const profile = mine.find((p) => p.id === profileId);
  if (!profile) { fail(res, 404, 'ملف التعريف غير موجود.'); return undefined; }
  return profile;
}

// ---------- SSRF guard for addon aggregator ----------
function isPrivateIp(ip) {
  if (net.isIPv4(ip)) {
    const [a, b] = ip.split('.').map(Number);
    return a === 0 || a === 10 || a === 127 ||
      (a === 172 && b >= 16 && b <= 31) ||
      (a === 192 && b === 168) ||
      (a === 169 && b === 254) ||
      (a === 100 && b >= 64 && b <= 127) ||
      a >= 224;
  }
  if (net.isIPv6(ip)) {
    const lower = ip.toLowerCase();
    if (lower === '::1' || lower === '::') return true;
    if (lower.startsWith('fe8') || lower.startsWith('fe9') ||
        lower.startsWith('fea') || lower.startsWith('feb')) return true; // link-local fe80::/10
    if (lower.startsWith('fc') || lower.startsWith('fd')) return true; // unique-local fc00::/7
    const mapped = lower.match(/^::ffff:(\d+\.\d+\.\d+\.\d+)$/);
    if (mapped) return isPrivateIp(mapped[1]);
    return false;
  }
  return true; // unparseable: reject
}
async function assertPublicHttpsUrl(url) {
  if (url.protocol !== 'https:') throw new Error('protocol');
  const host = url.hostname.toLowerCase().replace(/^\[|\]$/g, '');
  if (!host || host === 'localhost' || host.endsWith('.local') || host.endsWith('.internal')) {
    throw new Error('host');
  }
  if (net.isIP(host)) {
    if (isPrivateIp(host)) throw new Error('private-ip');
    return;
  }
  const records = await dns.lookup(host, { all: true, verbatim: true });
  if (!records.length || records.some((r) => isPrivateIp(r.address))) {
    throw new Error('dns-private');
  }
}
async function fetchAddonJson(target) {
  let current = new URL(target);
  for (let hop = 0; hop <= 3; hop++) {
    await assertPublicHttpsUrl(current); // re-validated on every redirect hop
    const upstream = await fetch(current, {
      redirect: 'manual',
      signal: AbortSignal.timeout(8000),
      headers: { accept: 'application/json' },
    });
    if (upstream.status >= 300 && upstream.status < 400) {
      const location = upstream.headers.get('location');
      if (!location || hop === 3) throw new Error('redirect');
      current = new URL(location, current);
      continue;
    }
    if (!upstream.ok) throw new Error('upstream');
    return upstream.json();
  }
  throw new Error('redirect');
}

// ---------- Routes ----------
async function handle(req, res) {
  const url = new URL(req.url, `http://${req.headers.host || 'localhost'}`);
  const pathname = url.pathname.replace(/\/+$/, '') || '/';
  const method = req.method;

  if (method === 'OPTIONS') return send(res, 204, {});

  if (pathname === '/health' && method === 'GET') {
    return send(res, 200, { ok: true, service: 'kovza-backend', version: '1.0.0', time: nowIso() });
  }
  if (pathname === '/' && method === 'GET') {
    return send(res, 200, { service: 'Kovza API', health: '/health' });
  }

  // ----- Auth -----
  if (pathname === '/auth/register' && method === 'POST') {
    if (rateLimited(req)) return fail(res, 429, 'محاولات كثيرة. انتظر قليلًا ثم حاول مجددًا.');
    const body = await readBody(req);
    const name = cleanStr(body.name, 60);
    const email = cleanStr(body.email, 254).toLowerCase();
    const password = typeof body.password === 'string' ? body.password : '';
    if (!name) return fail(res, 400, 'الاسم مطلوب.');
    if (!isEmail(email)) return fail(res, 400, 'البريد الإلكتروني غير صالح.');
    if (password.length < 8) return fail(res, 400, 'كلمة السر يجب أن تكون ٨ أحرف على الأقل.');
    if (db.users.some((u) => u.email === email)) return fail(res, 409, 'هذا البريد مسجل مسبقًا. سجّل الدخول.');
    const { salt, hash } = hashPassword(password);
    const user = { id: id(), name, email, salt, passwordHash: hash, createdAt: nowIso() };
    db.users.push(user);
    const profile = { id: id(), userId: user.id, name, color: '#E5A95C', isKids: false, createdAt: nowIso() };
    db.profiles.push(profile);
    saveDb();
    const publicDefaultProfile = publicProfile(profile);
    return send(res, 201, {
      token: signToken(user), user: publicUser(user),
      profile: publicDefaultProfile, profiles: [publicDefaultProfile],
    });
  }

  if (pathname === '/auth/login' && method === 'POST') {
    if (rateLimited(req)) return fail(res, 429, 'محاولات كثيرة. انتظر قليلًا ثم حاول مجددًا.');
    const body = await readBody(req);
    const email = cleanStr(body.email, 254).toLowerCase();
    const password = typeof body.password === 'string' ? body.password : '';
    const user = db.users.find((u) => u.email === email);
    if (!user || !verifyPassword(password, user.salt, user.passwordHash)) {
      return fail(res, 401, 'البريد أو كلمة السر غير صحيحة.');
    }
    return send(res, 200, {
      token: signToken(user), user: publicUser(user),
      profiles: profilesOf(user.id).map(publicProfile),
    });
  }

  // TMDB catalog is public; everything else below requires auth.
  const isPublicCatalog = pathname.startsWith('/tmdb/') && method === 'GET';
  const user = isPublicCatalog ? null : requireAuth(req, res);
  if (!isPublicCatalog && !user) return;

  if (pathname === '/me' && method === 'GET') {
    return send(res, 200, { user: publicUser(user), profiles: profilesOf(user.id).map(publicProfile) });
  }

  // حذف الحساب نهائيًا (مطلب App Store للتطبيقات ذات الحسابات)
  if (pathname === '/me' && method === 'DELETE') {
    // التخزين مفهرس بمعرّف المستخدم: library/progress = [userId][profileId]، addons = [userId]
    db.users = db.users.filter((u) => u.id !== user.id);
    db.profiles = db.profiles.filter((p) => p.userId !== user.id);
    delete db.library[user.id];
    delete db.progress[user.id];
    delete db.addons[user.id];
    for (const [code, room] of partyRooms) {
      if (room.hostId === user.id) partyRooms.delete(code);
    }
    saveDb();
    return send(res, 200, { ok: true, deleted: true });
  }

  // ----- مجمّع الإضافات مع كاش (منسّق فقط، لا تحويل فيديو ولا تخزين أفلام) -----
  if (pathname === '/addons/aggregate' && method === 'POST') {
    const body = await readBody(req);
    const manifestUrl = cleanStr(body.manifestUrl, 500);
    const resource = cleanStr(body.resource, 20);
    const type = cleanStr(body.type, 20);
    const itemId = cleanStr(body.id, 120);
    if (!['catalog', 'meta', 'stream', 'subtitles'].includes(resource) ||
        !['movie', 'series'].includes(type) || !itemId) {
      return fail(res, 400, 'طلب إضافة غير صحيح.');
    }
    let manifest;
    try { manifest = new URL(manifestUrl); } catch { return fail(res, 400, 'رابط الإضافة غير صحيح.'); }
    try { await assertPublicHttpsUrl(manifest); }
    catch { return fail(res, 400, 'الإضافات عبر HTTPS عام فقط.'); }
    const base = manifestUrl.replace(/\/manifest\.json$/, '');
    const target = `${base}/${resource}/${type}/${encodeURIComponent(itemId)}.json`;
    const cacheKey = target;
    const cached = addonCache.get(cacheKey);
    if (cached && Date.now() - cached.at < 5 * 60 * 1000) {
      return send(res, 200, { ...cached.data, _cache: 'hit' });
    }
    try {
      const data = await fetchAddonJson(target);
      addonCache.set(cacheKey, { at: Date.now(), data });
      if (addonCache.size > 500) addonCache.delete(addonCache.keys().next().value);
      return send(res, 200, { ...data, _cache: 'miss' });
    } catch {
      return fail(res, 502, 'تعذر الوصول للإضافة.');
    }
  }

  // ----- TMDB: كتالوج عربي حقيقي عبر الباك-إند (المفتاح لا يصل التطبيق) -----
  if (pathname.startsWith('/tmdb/') && method === 'GET') {
    const token = process.env.TMDB_TOKEN;
    if (!token) return fail(res, 501, 'TMDB غير مضبوط على الخادم.');
    const routes = {
      '/tmdb/trending': '/trending/all/week',
      '/tmdb/movies': '/movie/popular',
      '/tmdb/series': '/tv/popular',
      '/tmdb/top': '/movie/top_rated',
    };
    if (pathname === '/tmdb/season' || pathname === '/tmdb/details') {
      const tmdbId = (url.searchParams.get('id') || '').replace(/[^0-9]/g, '');
      if (!tmdbId) return fail(res, 400, 'معرّف العمل ناقص.');
      const isSeason = pathname === '/tmdb/season';
      const seasonNumber = Math.max(0, parseInt(url.searchParams.get('season') || '1', 10) || 0);
      const type = url.searchParams.get('type') === 'movie' ? 'movie' : 'tv';
      const tmdbTarget = isSeason
        ? `https://api.themoviedb.org/3/tv/${tmdbId}/season/${seasonNumber}?language=ar-SA`
        : `https://api.themoviedb.org/3/${type}/${tmdbId}?language=ar-SA`;
      const cachedDetail = addonCache.get(tmdbTarget);
      if (cachedDetail && Date.now() - cachedDetail.at < 30 * 60 * 1000) {
        return send(res, 200, { ...cachedDetail.data, _cache: 'hit' });
      }
      try {
        const upstream = await fetch(tmdbTarget, {
          headers: { Authorization: `Bearer ${token}`, accept: 'application/json' },
          signal: AbortSignal.timeout(10000),
        });
        if (!upstream.ok) return fail(res, 502, 'TMDB لم يستجب بنجاح.');
        const data = await upstream.json();
        let ageRating = null;
        let ageRatingRegion = null;
        if (!isSeason) {
          try {
            const certificationPath = type === 'movie'
              ? `/movie/${tmdbId}/release_dates`
              : `/tv/${tmdbId}/content_ratings`;
            const certificationResponse = await fetch(`https://api.themoviedb.org/3${certificationPath}`, {
              headers: { Authorization: `Bearer ${token}`, accept: 'application/json' },
              signal: AbortSignal.timeout(2500),
            });
            if (certificationResponse.ok) {
              const certificationData = await certificationResponse.json();
              const entries = certificationData.results || [];
              const preferred = [
                ...entries.filter((entry) => entry.iso_3166_1 === 'SA'),
                ...entries.filter((entry) => entry.iso_3166_1 === 'US'),
                ...entries.filter((entry) => !['SA', 'US'].includes(entry.iso_3166_1)),
              ];
              for (const entry of preferred) {
                const values = type === 'movie'
                  ? (entry.release_dates || []).map((release) => release.certification)
                  : [entry.rating];
                const certification = values.find((value) => typeof value === 'string' && value.trim());
                if (certification) {
                  ageRating = certification.trim();
                  ageRatingRegion = entry.iso_3166_1 || null;
                  break;
                }
              }
            }
          } catch { /* age ratings are optional; preserve the metadata response */ }
        }
        const payload = isSeason
          ? {
              season: data.season_number ?? seasonNumber,
              episodes: (data.episodes || []).map((e) => ({
                number: e.episode_number,
                title: e.name || '',
                airDate: e.air_date || null,
                runtime: e.runtime ?? null,
                overview: e.overview || '',
                rating: Math.round((e.vote_average || 0) * 10) / 10,
                still: e.still_path ? `https://image.tmdb.org/t/p/w500${e.still_path}` : null,
              })),
            }
          : {
              id: `tmdb:${type}:${data.id}`,
              title: data.title || data.name || '',
              kind: type === 'tv' ? 'مسلسل' : 'فيلم',
              year: Number((data.release_date || data.first_air_date || '0').slice(0, 4)) || 0,
              rating: Math.round((data.vote_average || 0) * 10) / 10,
              ratingSource: 'TMDB',
              ageRating,
              ageRatingRegion,
              synopsis: data.overview || '',
              runtime: data.runtime ?? (Array.isArray(data.episode_run_time) ? data.episode_run_time[0] ?? null : null),
              genres: (data.genres || []).map((g) => g.name),
              seasons: data.number_of_seasons ?? null,
              episodes: data.number_of_episodes ?? null,
              seasonList: (data.seasons || []).map((season) => ({
                number: season.season_number,
                name: season.name || '',
                episodeCount: season.episode_count ?? null,
                airDate: season.air_date || null,
              })),
              nextEpisode: data.next_episode_to_air ? {
                season: data.next_episode_to_air.season_number,
                number: data.next_episode_to_air.episode_number,
                title: data.next_episode_to_air.name || '',
                airDate: data.next_episode_to_air.air_date || null,
                runtime: data.next_episode_to_air.runtime ?? null,
              } : null,
              poster: data.poster_path ? `https://image.tmdb.org/t/p/w500${data.poster_path}` : null,
              backdrop: data.backdrop_path ? `https://image.tmdb.org/t/p/w1280${data.backdrop_path}` : null,
            };
        addonCache.set(tmdbTarget, { at: Date.now(), data: payload });
        return send(res, 200, { ...payload, _cache: 'miss' });
      } catch {
        return fail(res, 502, 'تعذر الوصول إلى TMDB.');
      }
    }
    if (pathname === '/tmdb/imdb') {
      const type = url.searchParams.get('type') === 'tv' ? 'tv' : 'movie';
      const id = (url.searchParams.get('id') || '').replace(/[^0-9]/g, '');
      if (!id) return fail(res, 400, 'معرّف العمل ناقص.');
      try {
        const upstream = await fetch(`https://api.themoviedb.org/3/${type}/${id}/external_ids`, {
          headers: { Authorization: `Bearer ${token}`, accept: 'application/json' },
          signal: AbortSignal.timeout(10000),
        });
        if (!upstream.ok) return fail(res, 502, 'TMDB لم يستجب بنجاح.');
        const data = await upstream.json();
        return send(res, 200, { imdbId: data.imdb_id || null });
      } catch {
        return fail(res, 502, 'تعذر الوصول إلى TMDB.');
      }
    }
    let tmdbPath = routes[pathname];
    const search = url.searchParams.get('q');
    if (pathname === '/tmdb/search' && search) {
      tmdbPath = `/search/multi?query=${encodeURIComponent(search)}&`;
    }
    if (!tmdbPath) return fail(res, 404, 'مسار TMDB غير معروف.');
    const sep = tmdbPath.includes('?') ? '' : '?';
    const target = `https://api.themoviedb.org/3${tmdbPath}${sep}language=ar-SA&page=1`;
    const cached = addonCache.get(target);
    if (cached && Date.now() - cached.at < 30 * 60 * 1000) {
      return send(res, 200, { ...cached.data, _cache: 'hit' });
    }
    try {
      const upstream = await fetch(target, {
        headers: { Authorization: `Bearer ${token}`, accept: 'application/json' },
        signal: AbortSignal.timeout(10000),
      });
      if (!upstream.ok) return fail(res, 502, 'TMDB لم يستجب بنجاح.');
      const data = await upstream.json();
      const items = (data.results || []).filter((r) => r.media_type !== 'person').map((r) => ({
        id: `tmdb:${r.media_type || (r.title ? 'movie' : 'tv')}:${r.id}`,
        title: r.title || r.name || '',
        kind: (r.media_type === 'tv' || r.name) && !r.title ? 'مسلسل' : 'فيلم',
        year: Number((r.release_date || r.first_air_date || '0').slice(0, 4)) || 0,
        rating: Math.round((r.vote_average || 0) * 10) / 10,
        ratingSource: 'TMDB',
        genreIds: Array.isArray(r.genre_ids) ? r.genre_ids : [],
        synopsis: r.overview || '',
        poster: r.poster_path ? `https://image.tmdb.org/t/p/w500${r.poster_path}` : null,
        backdrop: r.backdrop_path ? `https://image.tmdb.org/t/p/w1280${r.backdrop_path}` : null,
      }));
      const payload = { items };
      addonCache.set(target, { at: Date.now(), data: payload });
      return send(res, 200, { ...payload, _cache: 'miss' });
    } catch {
      return fail(res, 502, 'تعذر الوصول إلى TMDB.');
    }
  }

  // ----- Watch Party: عضوية الغرفة وحالتها فقط (لا روابط بث أو ترحيل فيديو) -----
  const publicPartyRoom = (room, viewer) => {
    const { memberIds, ...visible } = room;
    return { ...visible, isHost: room.hostId === viewer.id };
  };
  const hasPartyLink = (value) => /(?:https?:\/\/|rtsp:|rtmp:|mms:|magnet:|ftp:|(?:^|\s)www\.)/i.test(value);
  if (pathname === '/party' && method === 'POST') {
    const body = await readBody(req);
    const itemId = cleanStr(body.itemId, 120);
    const title = cleanStr(body.title, 160) || itemId;
    if (!title || hasPartyLink(title) || hasPartyLink(itemId)) {
      return fail(res, 400, 'أدخل عنوانًا أو معرّف عمل صالحًا؛ لا تُقبل روابط البث.');
    }
    const alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    let code;
    do {
      code = Array.from(crypto.randomBytes(6), (byte) => alphabet[byte % alphabet.length]).join('');
    } while (partyRooms.has(code));
    const room = {
      code,
      hostId: user.id,
      itemId,
      title,
      positionSeconds: 0,
      playing: false,
      updatedAt: nowIso(),
      members: [user.name],
      memberIds: [user.id],
    };
    partyRooms.set(room.code, room);
    return send(res, 201, { room: publicPartyRoom(room, user) });
  }
  const partyMatch = pathname.match(/^\/party\/([A-Z0-9]{6})$/);
  if (partyMatch && method === 'GET') {
    const room = partyRooms.get(partyMatch[1]);
    if (!room) return fail(res, 404, 'الغرفة غير موجودة.');
    if (!room.memberIds.includes(user.id)) return fail(res, 403, 'انضم إلى الغرفة أولًا.');
    return send(res, 200, { room: publicPartyRoom(room, user) });
  }
  if (partyMatch && method === 'PUT') {
    const room = partyRooms.get(partyMatch[1]);
    if (!room) return fail(res, 404, 'الغرفة غير موجودة.');
    const body = await readBody(req);
    const changesMetadata = body.title !== undefined || body.itemId !== undefined;
    if (changesMetadata && room.hostId !== user.id) {
      return fail(res, 403, 'تعديل عنوان الغرفة متاح للمضيف فقط.');
    }
    let updatedTitle;
    let updatedItemId;
    if (body.title !== undefined || body.itemId !== undefined) {
      if (body.title !== undefined) {
        updatedTitle = cleanStr(body.title, 160);
        if (!updatedTitle || hasPartyLink(updatedTitle)) return fail(res, 400, 'عنوان الغرفة غير صالح أو يحتوي رابطًا.');
      }
      if (body.itemId !== undefined) {
        updatedItemId = cleanStr(body.itemId, 120);
        if (hasPartyLink(updatedItemId)) return fail(res, 400, 'لا تُقبل روابط البث أو الروابط الخارجية.');
      }
    }
    if (body.join === true && !room.memberIds.includes(user.id)) {
      room.memberIds.push(user.id);
      room.members.push(user.name);
    }
    if (!room.memberIds.includes(user.id)) return fail(res, 403, 'انضم إلى الغرفة أولًا.');
    if (updatedTitle !== undefined) room.title = updatedTitle;
    if (updatedItemId !== undefined) room.itemId = updatedItemId;
    if (typeof body.positionSeconds === 'number' && Number.isFinite(body.positionSeconds)) {
      room.positionSeconds = Math.max(0, body.positionSeconds);
    }
    if (typeof body.playing === 'boolean') room.playing = body.playing;
    room.updatedAt = nowIso();
    return send(res, 200, { room: publicPartyRoom(room, user) });
  }
  if (partyMatch && method === 'DELETE') {
    const room = partyRooms.get(partyMatch[1]);
    if (!room) return fail(res, 404, 'الغرفة غير موجودة.');
    if (!room.memberIds.includes(user.id)) return fail(res, 403, 'لست عضوًا في هذه الغرفة.');
    if (room.hostId === user.id) {
      partyRooms.delete(room.code);
      return send(res, 200, { ok: true, closed: true });
    }
    const index = room.memberIds.indexOf(user.id);
    room.memberIds.splice(index, 1);
    room.members.splice(index, 1);
    room.updatedAt = nowIso();
    return send(res, 200, { ok: true, left: true, room: publicPartyRoom(room, user) });
  }

  // ----- Profiles CRUD -----
  if (pathname === '/profiles' && method === 'GET') {
    return send(res, 200, { profiles: profilesOf(user.id).map(publicProfile) });
  }
  if (pathname === '/profiles' && method === 'POST') {
    if (profilesOf(user.id).length >= MAX_PROFILES) {
      return fail(res, 409, `الحد الأقصى ${MAX_PROFILES} ملفات تعريف لكل حساب.`);
    }
    const body = await readBody(req);
    const name = cleanStr(body.name, 40);
    if (!name) return fail(res, 400, 'اسم ملف التعريف مطلوب.');
    const color = cleanStr(body.color, 20) || '#E5A95C';
    const profile = { id: id(), userId: user.id, name, color, isKids: !!body.isKids, createdAt: nowIso() };
    db.profiles.push(profile); saveDb();
    return send(res, 201, { profile: publicProfile(profile) });
  }
  const profileMatch = pathname.match(/^\/profiles\/([^/]+)$/);
  if (profileMatch && (method === 'PUT' || method === 'PATCH' || method === 'DELETE')) {
    const profile = profilesOf(user.id).find((p) => p.id === profileMatch[1]);
    if (!profile) return fail(res, 404, 'ملف التعريف غير موجود.');
    if (method === 'DELETE') {
      if (profilesOf(user.id).length <= 1) return fail(res, 409, 'لا يمكن حذف ملف التعريف الوحيد.');
      db.profiles = db.profiles.filter((p) => p.id !== profile.id);
      if (db.library[user.id]) delete db.library[user.id][profile.id];
      if (db.progress[user.id]) delete db.progress[user.id][profile.id];
      saveDb();
      return send(res, 200, { ok: true });
    }
    const body = await readBody(req);
    if (body.name !== undefined) {
      const name = cleanStr(body.name, 40);
      if (!name) return fail(res, 400, 'اسم ملف التعريف مطلوب.');
      profile.name = name;
    }
    if (body.color !== undefined) profile.color = cleanStr(body.color, 20) || profile.color;
    if (body.isKids !== undefined) profile.isKids = !!body.isKids;
    saveDb();
    return send(res, 200, { profile: publicProfile(profile) });
  }

  // ----- Library (per profile) -----
  if (pathname === '/library' && method === 'GET') {
    const profile = resolveProfile(user, url.searchParams.get('profileId'), res);
    if (profile === undefined) return;
    const items = (db.library[user.id] && profile && db.library[user.id][profile.id]) || [];
    return send(res, 200, { profileId: profile ? profile.id : null, items });
  }
  if (pathname === '/library' && method === 'PUT') {
    const body = await readBody(req);
    const profile = resolveProfile(user, body.profileId, res);
    if (profile === undefined) return;
    if (!profile) return fail(res, 400, 'لا يوجد ملف تعريف.');
    const items = body.items !== undefined ? body.items : body.itemIds;
    if (!Array.isArray(items) || items.length > 1000) {
      return fail(res, 400, 'المكتبة يجب أن تكون قائمة بحد أقصى ١٠٠٠ عنصر.');
    }
    db.library[user.id] = db.library[user.id] || {};
    db.library[user.id][profile.id] = items;
    saveDb();
    return send(res, 200, { profileId: profile.id, items });
  }

  // ----- Detailed progress (per profile) -----
  if (pathname === '/progress' && method === 'GET') {
    const profile = resolveProfile(user, url.searchParams.get('profileId'), res);
    if (profile === undefined) return;
    const map = (db.progress[user.id] && profile && db.progress[user.id][profile.id]) || {};
    return send(res, 200, { profileId: profile ? profile.id : null, progress: Object.values(map) });
  }
  if (pathname === '/progress' && method === 'PUT') {
    const body = await readBody(req);
    const profile = resolveProfile(user, body.profileId, res);
    if (profile === undefined) return;
    if (!profile) return fail(res, 400, 'لا يوجد ملف تعريف.');
    const records = Array.isArray(body.progress) ? body.progress : [body];
    if (records.length > 500) return fail(res, 400, 'عدد سجلات التقدم أكبر من الحد المسموح.');
    db.progress[user.id] = db.progress[user.id] || {};
    db.progress[user.id][profile.id] = db.progress[user.id][profile.id] || {};
    const saved = [];
    for (const r of records) {
      const itemId = cleanStr(r && r.itemId, 200);
      if (!itemId) return fail(res, 400, 'معرّف العمل itemId مطلوب.');
      const episodeId = r.episodeId ? cleanStr(r.episodeId, 200) : null;
      const positionSeconds = Math.max(0, Number(r.positionSeconds) || 0);
      const durationSeconds = Math.max(0, Number(r.durationSeconds) || 0);
      const percent = durationSeconds > 0
        ? Math.min(100, Math.round((positionSeconds / durationSeconds) * 10000) / 100)
        : (Number(r.percent) || 0);
      const record = {
        itemId, episodeId, positionSeconds, durationSeconds, percent,
        completed: r.completed !== undefined ? !!r.completed : percent >= 95,
        updatedAt: nowIso(),
      };
      db.progress[user.id][profile.id][`${itemId}::${episodeId || ''}`] = record;
      saved.push(record);
    }
    saveDb();
    return send(res, 200, { profileId: profile.id, progress: saved });
  }
  if (pathname === '/progress' && method === 'DELETE') {
    const profile = resolveProfile(user, url.searchParams.get('profileId'), res);
    if (profile === undefined) return;
    const itemId = url.searchParams.get('itemId') || '';
    const episodeId = url.searchParams.get('episodeId') || '';
    if (profile && db.progress[user.id] && db.progress[user.id][profile.id]) {
      delete db.progress[user.id][profile.id][`${itemId}::${episodeId}`];
      saveDb();
    }
    return send(res, 200, { ok: true });
  }

  // ----- Addons (per user) -----
  if (pathname === '/addons' && method === 'GET') {
    return send(res, 200, { addons: db.addons[user.id] || [] });
  }
  if (pathname === '/addons' && method === 'PUT') {
    const body = await readBody(req);
    const addons = body.addons;
    if (!Array.isArray(addons) || addons.length > 100) {
      return fail(res, 400, 'الإضافات يجب أن تكون قائمة بحد أقصى ١٠٠ عنصر.');
    }
    const sanitized = [];
    for (const addon of addons) {
      if (typeof addon === 'string') {
        if (addon.length > 200) return fail(res, 400, 'معرّف الإضافة النصي أطول من الحد المسموح.');
        sanitized.push(addon); // legacy clients sync identifiers as string[]
        continue;
      }
      if (!addon || typeof addon !== 'object' || Array.isArray(addon)) {
        return fail(res, 400, 'صيغة الإضافة غير صحيحة.');
      }
      const addonId = typeof addon.id === 'string' ? addon.id.trim() : '';
      const name = typeof addon.name === 'string' ? addon.name.trim() : '';
      const manifestURL = typeof addon.manifestURL === 'string' ? addon.manifestURL.trim() : '';
      if (!addonId || addonId.length > 200 || !name || name.length > 100 ||
          !manifestURL || manifestURL.length > 2048 || typeof addon.enabled !== 'boolean') {
        return fail(res, 400, 'بيانات الإضافة غير صحيحة أو تجاوزت حدود الطول.');
      }
      let parsedManifest;
      try { parsedManifest = new URL(manifestURL); }
      catch { return fail(res, 400, 'رابط بيان الإضافة غير صحيح.'); }
      if (parsedManifest.protocol !== 'https:' || !parsedManifest.hostname ||
          parsedManifest.username || parsedManifest.password) {
        return fail(res, 400, 'رابط بيان الإضافة يجب أن يكون HTTPS آمنًا.');
      }
      // Whitelist sync fields so clients cannot persist arbitrary properties.
      sanitized.push({ id: addonId, name, manifestURL, enabled: addon.enabled });
    }
    // Preserve the legacy de-duplication behavior, and deduplicate structured
    // records by id so all devices converge on one record per add-on.
    const byId = new Map();
    for (const addon of sanitized) {
      const key = typeof addon === 'string' ? `string:${addon}` : `object:${addon.id}`;
      byId.set(key, addon);
    }
    db.addons[user.id] = [...byId.values()];
    saveDb();
    return send(res, 200, { addons: db.addons[user.id] });
  }

  return fail(res, 404, 'المسار غير موجود.');
}

const server = http.createServer((req, res) => {
  handle(req, res).catch((err) => {
    if (!res.headersSent) fail(res, err.status || 500, err.status ? err.message : 'حدث خطأ في الخادم.');
    if (!err.status) console.error(err);
  });
});
server.listen(PORT, HOST, () => {
  console.log(`Kovza backend يعمل على http://${HOST}:${PORT} — البيانات في ${DB_FILE}`);
});
