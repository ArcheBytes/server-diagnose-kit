#!/usr/bin/env bash
# api-test.sh - Prueba una lista de endpoints HTTP y resume el resultado.
#
# Uso:
#   ./api-test.sh [-b URL_BASE] [-t SEGUNDOS] [-v] ARCHIVO
#
# Opciones:
#   -b URL_BASE  Prefijo para las rutas que no empiezan por http(s)://
#                (por defecto: http://localhost)
#   -t SEGUNDOS  Tiempo máximo por petición (por defecto: 10)
#   -v           Muestra las primeras 200 bytes de la respuesta cuando falla
#   -h           Ayuda
#
# Formato del archivo (una entrada por línea):
#   - Ruta relativa:   api/islas   o   /api/islas
#   - URL completa:    http://localhost/health
#   - Líneas vacías y las que empiezan por # se ignoran.
#
# Código de salida: 0 si todo responde 2xx/3xx; 1 si algún endpoint falla;
# 2 si hay error de uso.

set -u

BASE="http://localhost"
TIMEOUT=10
VERBOSO=0

uso() { sed -n '2,22p' "$0" | sed 's/^# \{0,1\}//'; }

while getopts ":b:t:vh" opt; do
  case "$opt" in
    b) BASE="$OPTARG" ;;
    t) TIMEOUT="$OPTARG" ;;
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
tmp="$(mktemp)"
trap 'rm -f "$tmp"' EXIT

printf '%-2s %-6s %-9s %-8s %s\n' "" "CÓDIGO" "TIEMPO" "BYTES" "ENDPOINT"

while IFS= read -r linea || [[ -n "$linea" ]]; do
  linea="${linea%$'\r'}"                     # quita el retorno de carro de Windows
  linea="${linea#"${linea%%[![:space:]]*}"}" # recorta espacios iniciales
  linea="${linea%"${linea##*[![:space:]]}"}" # recorta espacios finales
  [[ -z "$linea" || "$linea" == \#* ]] && continue

  if [[ "$linea" =~ ^https?:// ]]; then
    url="$linea"
  else
    url="$BASE/${linea#/}"
  fi

  total=$((total + 1))
  # curl devuelve 000 como código si no hay conexión; -s oculta progreso, -S muestra errores
  salida="$(curl -sS -o "$tmp" --max-time "$TIMEOUT" \
            -w '%{http_code} %{time_total} %{size_download}' "$url" 2>&1)"
  rc=$?

  if [[ $rc -ne 0 ]]; then
    code="000"; tiempo="-"; bytes="-"
  else
    read -r code tiempo bytes <<< "$salida"
  fi

  # El relleno se calcula antes de añadir los colores para que las columnas
  # queden alineadas. La marca (✔/✘) se ve aunque no haya colores.
  code_pad="$(printf '%-6s' "$code")"
  if [[ "$code" =~ ^[23] ]]; then
    marca="${VERDE}✔${FIN}"; estado="${VERDE}${code_pad}${FIN}"; ok=$((ok + 1))
  else
    if [[ "$code" == "000" ]]; then color="$AMARILLO"; else color="$ROJO"; fi
    marca="${color}✘${FIN}"; estado="${color}${code_pad}${FIN}"
    fallos=$((fallos + 1)); lista_fallos+=("$code  $url")
  fi

  [[ "$tiempo" != "-" ]] && tiempo="${tiempo}s"
  printf '%s  %s %-9s %-8s %s\n' "$marca" "$estado" "$tiempo" "$bytes" "$url"

  if [[ $VERBOSO -eq 1 && ! "$code" =~ ^[23] ]]; then
    if [[ "$code" == "000" ]]; then
      echo "       └─ sin respuesta: $salida"
    else
      echo "       └─ $(head -c 200 "$tmp" | tr '\n' ' ')"
    fi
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
