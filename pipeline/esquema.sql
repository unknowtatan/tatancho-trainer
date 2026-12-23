-- Tatancho Trainer: esquema único. Lo crea el pipeline (PC) y lo sigue usando la app (celular).
-- Los id de positions y lessons son estables (hash del contenido): al regenerar la base con
-- partidas nuevas, el progreso guardado en el celular sigue apuntando a la misma lección.
PRAGMA foreign_keys = ON;
-- Súbelo al cambiar tablas o CHECK, junto con Base.esquema: la app migra el progreso sola.
PRAGMA user_version = 2;

CREATE TABLE IF NOT EXISTS meta (
  key TEXT PRIMARY KEY, value TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS openings (
  id TEXT PRIMARY KEY,               -- slug: 'gambito-de-rey'
  name TEXT NOT NULL,
  is_core INTEGER NOT NULL DEFAULT 0 -- 1 = arma principal de Tatancho
);

-- Una fila por posición única. epd = FEN sin contadores: es la llave de transposición.
CREATE TABLE IF NOT EXISTS positions (
  id TEXT PRIMARY KEY,
  epd TEXT NOT NULL UNIQUE,
  zobrist TEXT NOT NULL,             -- Polyglot 64 bits en hexadecimal ('' si la creó la app)
  side TEXT NOT NULL CHECK (side IN ('w','b')),
  ply INTEGER NOT NULL,              -- medias jugadas ya hechas en la ruta más corta vista
  opening_id TEXT REFERENCES openings(id),
  n_tatancho INTEGER NOT NULL DEFAULT 0,   -- victorias de Tatancho que pasan por aquí
  n_masters INTEGER NOT NULL DEFAULT 0,    -- victorias de los ídolos que pasan por aquí
  is_bridge INTEGER NOT NULL DEFAULT 0,    -- 1 = la comparten Tatancho y un ídolo
  engine TEXT, nodes INTEGER, depth INTEGER -- NULL si no se analizó
);
CREATE INDEX IF NOT EXISTS ix_positions_bridge ON positions(is_bridge);

-- MultiPV de Stockfish. cp siempre desde el bando que mueve; mate se codifica como +-(10000-n).
CREATE TABLE IF NOT EXISTS engine_lines (
  position_id TEXT NOT NULL REFERENCES positions(id) ON DELETE CASCADE,
  rank INTEGER NOT NULL, uci TEXT NOT NULL, cp INTEGER NOT NULL,
  attack INTEGER NOT NULL DEFAULT 0, -- índice de ataque 0-100 (estilo.py / estilo.dart)
  pv TEXT NOT NULL DEFAULT '',
  PRIMARY KEY (position_id, uci)
);

-- Qué se jugó de verdad en cada posición, por origen.
CREATE TABLE IF NOT EXISTS moves (
  position_id TEXT NOT NULL REFERENCES positions(id) ON DELETE CASCADE,
  source TEXT NOT NULL CHECK (source IN ('tatancho','rival','tal','marshall','morphy')),
  uci TEXT NOT NULL,
  n_wins INTEGER NOT NULL DEFAULT 0, -- veces en partidas ganadas por el dueño del dataset
  n_games INTEGER NOT NULL DEFAULT 0,-- veces en todas las partidas (solo tatancho/rival)
  score REAL,                        -- puntos/partidas de Tatancho; NULL en los ídolos
  game_ref TEXT,
  PRIMARY KEY (position_id, source, uci)
);

CREATE TABLE IF NOT EXISTS lessons (
  id TEXT PRIMARY KEY,
  mode TEXT NOT NULL CHECK (mode IN ('mejorar','idolos','refutacion','rival')),
  kind TEXT NOT NULL CHECK (kind IN ('dorada','alerta','idolo','refutacion','propia','profunda','rival','maestro')),
  source TEXT NOT NULL CHECK (source IN ('tatancho','tal','marshall','morphy','rival')),
  master_ref TEXT,                   -- 'Tal – Smyslov, 1959' o enlace de Lichess
  position_id TEXT NOT NULL REFERENCES positions(id),
  opening_id TEXT REFERENCES openings(id),
  lead TEXT NOT NULL DEFAULT '',     -- jugadas UCI desde el inicio, separadas por espacio
  played_uci TEXT,                   -- la jugada histórica (mía o del ídolo)
  solution_uci TEXT NOT NULL,        -- la respuesta que se enseña
  accepted TEXT NOT NULL,            -- UCI válidas, separadas por espacio
  engine_uci TEXT,                   -- primera opción de Stockfish
  cp_solution INTEGER, cp_played INTEGER,
  win_loss REAL,                     -- puntos de % de victoria que pierde played_uci
  attack INTEGER NOT NULL DEFAULT 0,
  frequency INTEGER NOT NULL DEFAULT 0,
  score REAL,                        -- rendimiento real de Tatancho con played_uci
  is_bridge INTEGER NOT NULL DEFAULT 0,
  continuation TEXT NOT NULL DEFAULT '', -- jugadas UCI que se animan tras responder
  explanation TEXT NOT NULL,
  priority REAL NOT NULL DEFAULT 0,  -- orden de aparición de lecciones nuevas
  parent_id TEXT,                    -- lección de la que nació (auto-evolución)
  created_by TEXT NOT NULL DEFAULT 'pipeline' CHECK (created_by IN ('pipeline','app')),
  active INTEGER NOT NULL DEFAULT 1
);
CREATE INDEX IF NOT EXISTS ix_lessons_mode ON lessons(mode, active, priority DESC);
CREATE INDEX IF NOT EXISTS ix_lessons_opening ON lessons(opening_id);

-- Una fila por partida clasificatoria tuya en un curso. De aquí sale el Elo de rendimiento por línea;
-- «Actualizar desde Lichess» agrega las nuevas.
CREATE TABLE IF NOT EXISTS course_games (
  game_id TEXT PRIMARY KEY, course TEXT NOT NULL,
  played_utc TEXT NOT NULL,          -- 'AAAA.MM.DD HH:MM:SS'
  speed TEXT NOT NULL, my_elo INTEGER NOT NULL, rival_elo INTEGER NOT NULL, points REAL NOT NULL
);
CREATE INDEX IF NOT EXISTS ix_course_games ON course_games(course, speed, played_utc);

-- Leitner de 6 cajas: intervalos 0,1,3,7,16,35 días. Lo escribe solo la app.
CREATE TABLE IF NOT EXISTS srs_progress (
  lesson_id TEXT PRIMARY KEY REFERENCES lessons(id) ON DELETE CASCADE,
  box INTEGER NOT NULL DEFAULT 0 CHECK (box BETWEEN 0 AND 5),
  due_day INTEGER NOT NULL,          -- días desde 1970-01-01, hora local
  reps INTEGER NOT NULL DEFAULT 0, lapses INTEGER NOT NULL DEFAULT 0,
  last_day INTEGER,
  deepened INTEGER NOT NULL DEFAULT 0 -- 1 = ya generó su lección más profunda
);
CREATE INDEX IF NOT EXISTS ix_srs_due ON srs_progress(due_day);

-- Un renglón por día entrenado: de aquí salen la racha y el XP.
CREATE TABLE IF NOT EXISTS stats (
  day INTEGER PRIMARY KEY,
  xp INTEGER NOT NULL DEFAULT 0, correct INTEGER NOT NULL DEFAULT 0,
  wrong INTEGER NOT NULL DEFAULT 0, sessions INTEGER NOT NULL DEFAULT 0
);

-- Módulo Rival: su libro de las primeras 15 jugadas, armado con sus partidas. Lo llena la app.
-- Un rival puede sumar varias cuentas (la actual y una anterior); cada fila recuerda de cuál salió.
CREATE TABLE IF NOT EXISTS rivals (
  username TEXT PRIMARY KEY COLLATE NOCASE,
  rating INTEGER NOT NULL DEFAULT 1500, speed TEXT NOT NULL DEFAULT '',
  h2h_me REAL, h2h_rival REAL,        -- historial entre los dos, según Lichess
  fetched_ms INTEGER NOT NULL DEFAULT 0
);
CREATE TABLE IF NOT EXISTS rival_accounts (
  username TEXT NOT NULL COLLATE NOCASE REFERENCES rivals(username) ON DELETE CASCADE,
  account TEXT NOT NULL COLLATE NOCASE,
  origin TEXT NOT NULL CHECK (origin IN ('lichess','pgn')),
  n_games INTEGER NOT NULL,
  PRIMARY KEY (username, account)
);
CREATE TABLE IF NOT EXISTS rival_moves (
  username TEXT NOT NULL COLLATE NOCASE, account TEXT NOT NULL COLLATE NOCASE,
  epd TEXT NOT NULL, uci TEXT NOT NULL,
  mine INTEGER NOT NULL,              -- 1 = la jugó él; 0 = se la jugaron a él
  n INTEGER NOT NULL, points REAL NOT NULL, -- puntos del rival
  lead TEXT NOT NULL DEFAULT '',      -- jugadas UCI hasta aquí
  PRIMARY KEY (username, epd, uci, mine, account),
  FOREIGN KEY (username, account) REFERENCES rival_accounts(username, account) ON DELETE CASCADE
);
CREATE TABLE IF NOT EXISTS rival_openings (
  username TEXT NOT NULL COLLATE NOCASE, account TEXT NOT NULL COLLATE NOCASE,
  opening TEXT NOT NULL, color TEXT NOT NULL CHECK (color IN ('w','b')),
  n INTEGER NOT NULL, points REAL NOT NULL,
  PRIMARY KEY (username, account, opening, color),
  FOREIGN KEY (username, account) REFERENCES rival_accounts(username, account) ON DELETE CASCADE
);
