# Tatancho Trainer

Entrenador de ajedrez para Android, al estilo Duolingo, hecho con las partidas de `Tatancho` en Lichess.
Lleva Stockfish 19 adentro y funciona sin internet y sin servicios de Google.

## Qué hace

- **Cuatro cursos a fondo con blancas:** Gambito Halloween, Chigorin (2.De2 contra la Francesa), Grand Prix y
  Blackmar-Diemer. Cada día eliges uno, como un idioma, y avanzas por unidades: la entrada, el desarrollo, el
  ataque y a fondo (hasta la jugada 15).
- **Dos verdades por jugada:** cuánto rindes tú con ella y qué dice Stockfish en frío, con su riesgo
  (sano, calculado, alto, extremo).
- **Elo de rendimiento por línea:** histórico y últimas 30 partidas, por ritmo. «Actualizar desde Lichess» suma
  las nuevas; solo dice que sube o baja si la diferencia supera el margen de error.
- **Análisis de partida:** explica jugada tras jugada qué pasó, por qué falló y qué era mejor. Acepta tus partidas
  recientes, un enlace de Lichess, un PGN o la partida que acabas de simular. Stockfish corre en el celular: primero una
  lectura rápida y luego 3 segundos por jugada, 10 en los momentos críticos.
- **Mis libros:** desde la posición que elijas, las próximas 8 jugadas con poda asimétrica: en tu turno solo la mejor; en el
  del rival, la mejor y las más jugadas. Cada posición tuya se vuelve lección, y corrige las que enseñen otra jugada. 5 segundos por jugada y 30 en las críticas. Queda guardado y el análisis de partidas las consulta sin volver a calcular.
- **Bienvenida:** la primera vez pide el usuario de Lichess. Si no es quien trae el paquete, apaga sus lecciones
  personales, borra sus estadísticas y arranca con las partidas de quien entra.
- **Cursos a la medida:** mira qué juegas más con blancas y con negras y te arma el curso con su libro. La primera vez pregunta
  además si hay un rival que quieras vencer, y pide su usuario.
- **Simular a un rival:** copia las aperturas que jugó contra ti; al salir de ellas sigue Stockfish con su Elo. Si
  nunca se han enfrentado, usa sus partidas contra otros y lo dice.
- **Mis errores:** Stockfish repasa tus partidas de Lichess, clasifica cada error grave, lo vuelve lección y te dice
  qué se repite: tipo, fase, reloj y ventajas que no ganas.
- **Táctica y finales:** 42.467 ejercicios en 14 temas, elegidos de la base abierta de Lichess. Un examen de 12 da el nivel
  general; cada tema se ajusta con lo que respondes y solo se llama «punto flojo» con al menos 5 ejercicios hechos.
- **¿Qué pensaste?:** antes de ver el análisis señalas dónde cambió la partida y qué te pasó; luego lo comparas con
  Stockfish. Se apaga en Ajustes.
- **Plan de la semana:** 14 sesiones cortas repartidas según la fase donde más pierdes. Avanza solo al entrenar.
- **Saludo del día:** una frase al azar en cada uso (fechas especiales, humor, tus cursos y tus datos) y qué hacer hoy, con otra idea a la mano.
- **Ganar lo ganado:** las posiciones en que estuviste claramente mejor y no ganaste vuelven para jugarlas contra
  Stockfish. Empieza en 1600 y sube 200 cada vez que lo logras.
- **Como en una partida:** ejercicios mezclados sin decir el tema, y «Calcula sin mover», en que la línea entera se
  resuelve con las piezas quietas. Empieza en 2 jugadas propias y sube a 4 según aciertes.
- **Respuestas humanas del Halloween:** `assets/gente.txt` resume 45.212 partidas públicas de Lichess (CC0), solo con
  conteos. Completa el libro y el sparring donde faltan partidas tuyas. Se regenera con `pipeline/halloween_lichess.py`,
  `halloween_jugadas.py` y `halloween_arbol.py`, que necesitan `pyarrow`.
- **Tu perfil:** un diagrama de araña con el Elo estimado en táctica, finales, apertura, medio juego y tu apertura más
  jugada con cada color, frente a cuando empezaste. Apertura y medio juego se calibraron con partidas reales de blitz
  (`pipeline/calibrar_fases.py`); en bullet lo que se cede por jugada no distingue niveles y no se estima.
- **Tu caballo:** crece y se viste con lo que dominas. Cada curso y cada fortaleza da una prenda con tres estrellas.
- **Sin cuenta de Lichess:** un nombre y un nivel bastan. Partidas contra diez niveles de rival que suben contigo, y de
  cada una salen lecciones. En Ajustes se conecta Lichess después, sin perder el progreso.
- **Varios jugadores:** cada persona tiene su propia base en el celular. En Ajustes, «Cambiar de jugador» cierra la
  sesión y permite abrir uno guardado o empezar con uno nuevo.
- **Copia de seguridad:** guarda todo tu progreso en un archivo y lo recupera en otro teléfono, desde Ajustes.
- **Tu bando:** cada apertura se estudia con blancas, negras o ambos. Los cuatro cursos nacen con blancas.
- **Tres modos:** mejorar tus líneas, escuela de ídolos (Tal, Marshall, Morphy) y refutación.
- **Rivales:** guarda los usuarios de Lichess que quieras, arma su árbol de 15 jugadas, busca sus puntos de
  quiebre y juega contra su libro.
- **Laboratorio (auto-evolución):** líneas nuevas armadas a mano, líneas dominadas que se alargan solas y
  partidas recientes convertidas en lecciones.
- **Repaso Leitner** (0, 1, 3, 7, 16 y 35 días), racha, XP y avance por apertura.

Solo usan internet «Actualizar desde Lichess» y «agregar rival».

## Por qué este stack

| Pieza | Elección | Razón |
|---|---|---|
| App | Flutter | Un APK nativo; no depende de Play Services, así que sirve en GrapheneOS |
| Tablero y reglas | chessground y dartchess | Son los de la app oficial de Lichess |
| Motor | Stockfish 19 arm64 oficial | Va como `libstockfish.so` y se ejecuta desde la carpeta nativa, la única que Android permite |
| Datos | SQLite (sqflite) | El mismo esquema en el PC y en el celular |
| Pipeline | Python y python-chess | Lee PGN y habla UCI |

## Carpetas

```
pipeline/   tatancho_pipeline.py, estilo.py, esquema.sql, tests/
data/       PGN y caché de Stockfish (fuera de git)
app/lib/    base, motor, evolucion, lichess, ajedrez, estilo y pantallas/
app/assets/ tatancho.db y ejercicios.db (los genera el pipeline), con su marca de versión
```

El esquema completo y comentado está en [pipeline/esquema.sql](pipeline/esquema.sql).

## De los PGN al APK, en 4 pasos

1. **Preparar.** Copia `.env.example` a `.env`, pon la ruta de Stockfish, crea `.venv` e instala
   `chess python-dotenv pytest`. Deja tus partidas en `data/raw/tatancho_todas.pgn` y las de los ídolos en
   `data/raw/maestros/{Tal,Marshall,Morphy}/`.
2. **Generar las lecciones.** `python pipeline/tatancho_pipeline.py`. Si se corta, sigue donde iba.
   Para los ejercicios, baja `lichess_db_puzzle.csv.zst` de database.lichess.org y pásalo descomprimido a
   `python pipeline/ejercicios.py` por la entrada estándar.
3. **Probar.** `python -m pytest pipeline/tests -q` y, dentro de `app/`, `flutter analyze` y `flutter test`.
4. **Compilar.** Copia el Stockfish `android-armv8` oficial a
   `app/android/app/src/main/jniLibs/arm64-v8a/libstockfish.so` y corre, dentro de `app/`,
   `flutter build apk --release --target-platform android-arm64`.

Para agregar otro curso: una fila en `RAMAS` (pipeline) y otra en `ramas` (`app/lib/ajedrez.dart`).

La llave de publicación va en `app/android/keystore.properties`, fuera de git. Sin ella el APK se firma con la
llave de depuración: sirve para probar, no para publicar.

## Cómo se clasifica

La pérdida se mide en puntos de probabilidad de victoria, no en peones: hasta 5 es sana y desde 10 es un error.
En los cursos se compara cada jugada con la mejor **de su misma posición**: es buena si cede hasta 0,7. Así un
gambito que parte en −2 conserva sus continuaciones, y la etiqueta de riesgo queda siempre visible.

## Licencia

GPL-3.0, porque incluye Stockfish, chessground y dartchess, que son GPL-3.0. Quien reciba el APK tiene derecho al
código fuente. Las partidas de los ídolos vienen de pgnmentor.com. Los ejercicios son de la
base de Lichess, de dominio público (CC0).
