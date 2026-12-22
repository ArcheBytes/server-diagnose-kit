#!/usr/bin/env bash
# rutas.sh - Lista todas las rutas HTTP declaradas en el código de una API.
# Detecta: Flask (@app.route, @bp.get...), FastAPI (@router.get...), Express (app.get...),
#          Django (path/re_path) y add_url_rule.
# Uso:  ./rutas.sh [-u] [DIRECTORIO_O_ARCHIVO ...]     (por defecto: el directorio actual)
#       -u  muestra solo las rutas únicas, sin archivo ni línea
set -uo pipefail

UNICAS=0
if [ "${1:-}" = "-u" ]; then UNICAS=1; shift; fi
[ "$#" -gt 0 ] || set -- .

# Un literal de ruta: entre comillas simples o dobles y empezando por "/"
RUTA="[\"'](/[^\"']*)[\"']"
# Llamada o decorador:  algo.route( / algo.get( / app.use( ...  seguido de la ruta
PAT_CALL="[A-Za-z_][A-Za-z0-9_]*\.(route|get|post|put|delete|patch|head|options|all|use|add_url_rule|api_route)[[:space:]]*\([[:space:]]*$RUTA"
# Django: path('api/x/', ...) / re_path(r'^x$', ...)
PAT_DJANGO="(^|[^A-Za-z_.])(re_)?path[[:space:]]*\([[:space:]]*r?[\"']([^\"']*)[\"']"

salida() {
    local archivo="$1" linea="$2" metodos="$3" ruta="$4"
    printf '%s:%s\t%s\t%s\n' "$archivo" "$linea" "$metodos" "$ruta"
}

procesar() {
    local f="$1" n txt verbo metodos ruta
    local resto trozo
    while IFS= read -r l; do
        n="${l%%:*}"; txt="${l#*:}"
        resto="$txt"
        while [[ "$resto" =~ $PAT_CALL ]]; do
            verbo="${BASH_REMATCH[1]}"; ruta="${BASH_REMATCH[2]}"; trozo="${BASH_REMATCH[0]}"
            case "$verbo" in
                route|add_url_rule|api_route)
                    if [[ "$txt" =~ methods[[:space:]]*=[[:space:]]*[\[\(]([^\]\)]*)[\]\)] ]]; then
                        metodos="$(printf '%s' "${BASH_REMATCH[1]}" | tr -d "\"' " | tr ',' '|' | tr '[:lower:]' '[:upper:]')"
                    else
                        metodos="GET"
                    fi ;;
                all|use) metodos="ANY" ;;
                *) metodos="$(printf '%s' "$verbo" | tr '[:lower:]' '[:upper:]')" ;;
            esac
            salida "$f" "$n" "$metodos" "$ruta"
            resto="${resto#*"$trozo"}"
        done
        resto="$txt"
        while [[ "$resto" =~ $PAT_DJANGO ]]; do
            trozo="${BASH_REMATCH[0]}"
            salida "$f" "$n" "DJANGO" "/${BASH_REMATCH[3]}"
            resto="${resto#*"$trozo"}"
        done
    done < <(grep -nE "\.(route|get|post|put|delete|patch|head|options|all|use|add_url_rule|api_route)[[:space:]]*\(|(^|[^A-Za-z_.])(re_)?path[[:space:]]*\(" "$f" 2>/dev/null)
}

{
    while IFS= read -r -d '' f; do
        procesar "$f"
    done < <(find "$@" -type f \( -name '*.py' -o -name '*.js' -o -name '*.mjs' -o -name '*.ts' -o -name '*.php' -o -name '*.rb' \) \
                 -not -path '*/node_modules/*' -not -path '*/.git/*' -not -path '*/venv/*' -not -path '*/.venv/*' -print0 2>/dev/null)
} | {
    if [ "$UNICAS" -eq 1 ]; then
        awk -F'\t' '{print $3}' | sort -u
    else
        sort -t$'\t' -k1,1V
    fi
}
