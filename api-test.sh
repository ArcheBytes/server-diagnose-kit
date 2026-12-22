#!/usr/bin/env bash
# api-test.sh - Prueba una lista de endpoints HTTP y resume el resultado.
#
# Uso:
#   ./api-test.sh [-b URL_BASE] [-t SEGUNDOS] [-m BYTES] [-v] ARCHIVO
#
# Opciones:
#   -b URL_BASE  Prefijo para las rutas que no empiezan por http(s)://
#                (por defecto: http://localhost)
#   -t SEGUNDOS  Tiempo máximo por petición (por defecto: 10)
#   -m BYTES     Máximo de bytes del mensaje del servidor que se muestra (por defecto: 300)
#   -v           Muestra también el cuerpo de las respuestas correctas
#   -h           Ayuda
#
# Formato del archivo (una entrada por línea):
#   - Ruta relativa:   api/islas   o   /api/islas
#   - URL completa:    http://localhost/health
#   - Líneas vacías y las que empiezan por # se ignoran.
#   - Si la línea tiene varias columnas separadas por espacios o tabuladores
#     (salida de routes.sh), se usa la última.
#
# Los fallos (código distinto de 2xx/3xx) muestran siempre el mensaje que devuelve el
# servidor, o el error de curl si no hay conexión.
#
# Código de salida: 0 si todo responde 2xx/3xx; 1 si algún endpoint falla;
# 2 si hay error de uso.

set -u

BASE="http://localhost"
TIMEOUT=10
MAXBYTES=300
VERBOSO=0

uso() { sed -n '2,27p' "$0" | sed 's/^# \{0,1\}//'; }

while getopts ":b:t:m:vh" opt; do
  case "$opt" in
    b) BASE="$OPTARG" ;;
    t) TIMEOUT="$OPTARG" ;;
    m) MAXBYTES="$OPTARG" ;;
    v) VERBOSO=1 ;;
    h) uso; exit 0 ;;
    :) echo "Falta el valor de -$OPTARG" >&2; exit 2 ;;
    *) echo "Opción no válida: -$OPTARG" >&2; uso >&2; exit 2 ;;
  esac
done
shift $((OPTIND - 1))

ARCHIVO="${1:-}"
if [[ -z "$ARCHIVO" || ! -r "$ARCHIVO" ]]; then
  echo "Indica un archivo legible con la lista de endpoints." >&2
  uso >&2
  exit 2
fi
command -v curl >/dev/null || { echo "Necesito curl instalado." >&2; exit 2; }

# Colores solo si la salida es un terminal
if [[ -t 1 ]]; then
  VERDE=$'\e[32m'; ROJO=$'\e[31m'; AMARILLO=$'\e[33m'; FIN=$'\e[0m'
else
  VERDE=""; ROJO=""; AMARILLO=""; FIN=""
fi

BASE="${BASE%/}"
total=0; ok=0; fallos=0
lista_fallos=()
tmp="$(mktemp)"; err="$(mktemp)"
trap 'rm -f "$tmp" "$err"' EXIT

# Cuerpo de la respuesta en una sola línea, sin espacios repetidos y recortado
mensaje_cuerpo() {
  head -c "$MAXBYTES" "$tmp" | tr '\r\n\t' '   ' | tr -s ' ' | sed 's/^ //; s/ $//'
}

printf '%-2s %-6s %-9s %-8s %s\n' "" "CÓDIGO" "TIEMPO" "BYTES" "ENDPOINT"

while IFS= read -r linea || [[ -n "$linea" ]]; do
  linea="${linea%$'\r'}"                     # quita el retorno de carro de Windows
  linea="${linea#"${linea%%[![:space:]]*}"}" # recorta espacios iniciales
  linea="${linea%"${linea##*[![:space:]]}"}" # recorta espacios finales
  [[ -z "$linea" || "$linea" == \#* ]] && continue
  linea="${linea##*[[:space:]]}"             # si hay columnas, se queda con la última

  if [[ "$linea" =~ ^https?:// ]]; then
    url="$linea"
  else
    url="$BASE/${linea#/}"
  fi

  total=$((total + 1))
  : > "$tmp"; : > "$err"
  salida="$(curl -sS -o "$tmp" --max-time "$TIMEOUT" \
            -w '%{http_code} %{time_total} %{size_download}' "$url" 2>"$err")"
  rc=$?

  if [[ $rc -ne 0 ]]; then
    code="000"; tiempo="-"; bytes="-"
  else
    read -r code tiempo bytes <<< "$salida"
  fi

  code_pad="$(printf '%-6s' "$code")"
  correcto=0
  if [[ "$code" =~ ^[23] ]]; then
    correcto=1
    marca="${VERDE}✔${FIN}"; estado="${VERDE}${code_pad}${FIN}"; ok=$((ok + 1))
  else
    if [[ "$code" == "000" ]]; then color="$AMARILLO"; else color="$ROJO"; fi
    marca="${color}✘${FIN}"; estado="${color}${code_pad}${FIN}"
    fallos=$((fallos + 1))
  fi

  [[ "$tiempo" != "-" ]] && tiempo="${tiempo}s"
  printf '%s  %s %-9s %-8s %s\n' "$marca" "$estado" "$tiempo" "$bytes" "$url"

  # Mensaje del servidor (fallos) o error de curl (sin conexión)
  msg=""
  if [[ $correcto -eq 0 ]]; then
    if [[ "$code" == "000" ]]; then
      msg="$(tr '\n' ' ' < "$err" | sed 's/^curl: //; s/ $//')"
      [[ -n "$msg" ]] || msg="sin respuesta (curl código $rc)"
    else
      msg="$(mensaje_cuerpo)"
      [[ -n "$msg" ]] || msg="(respuesta vacía)"
    fi
    echo "       └─ $msg"
    lista_fallos+=("$code  $url"$'\n'"       └─ $msg")
  elif [[ $VERBOSO -eq 1 ]]; then
    echo "       └─ $(mensaje_cuerpo)"
  fi
done < "$ARCHIVO"

echo
echo "Total: $total   ✔ Correctos: $ok   ✘ Con fallo: $fallos"
if [[ $fallos -gt 0 ]]; then
  echo
  echo "Endpoints con fallo:"
  for f in "${lista_fallos[@]}"; do echo "  ✘ $f"; done
fi
[[ $fallos -eq 0 ]]
