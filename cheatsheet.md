# Cheatsheet de psql

Los comandos que empiezan por `\` son metacomandos de psql: no llevan `;` al final. Las sentencias SQL sí.

## Conectar y salir

| Comando | Qué hace |
| --- | --- |
| `psql -U usuario -d base` | Conecta en local por socket |
| `psql -h host -p 5432 -U usuario -d base` | Conecta por red (pide contraseña) |
| `docker exec -it contenedor psql -U usuario -d base` | Entra desde el host en un contenedor |
| `docker exec -it contenedor sh -c 'psql -U "$POSTGRES_USER" -d "$POSTGRES_DB"'` | Igual, leyendo usuario y base de las variables del contenedor |
| `psql -U usuario -d base -c "SELECT 1;"` | Ejecuta una sola orden y sale |
| `\conninfo` | Muestra usuario, base y modo de conexión actuales |
| `\q` o Ctrl+D | Sale de psql |

Si el rol `postgres` no existe, el superusuario tiene otro nombre: está en la variable `POSTGRES_USER` del contenedor.

## Ayuda y opciones de pantalla

| Comando | Qué hace |
| --- | --- |
| `\?` | Lista todos los metacomandos |
| `\h` | Lista las sentencias SQL con ayuda |
| `\h CREATE TABLE` | Sintaxis de una sentencia concreta |
| `\x` | Activa o desactiva la vista ampliada (un campo por línea), útil con textos largos |
| `\x auto` | Amplía solo cuando la fila no cabe en pantalla |
| `\timing` | Muestra cuánto tarda cada consulta |
| `\pset pager off` | Desactiva el paginador (`q` sale de él si está activo) |
| `\! comando` | Ejecuta un comando de la shell sin salir de psql |
| `\g` | Repite la última consulta |
| `\e` | Edita la última consulta en el editor |
| `\echo texto` | Imprime un texto (útil en scripts) |

Un comando de la shell, como `grep` o `ls`, escrito en psql sin `\!` no funciona: psql lo toma por SQL y da error de sintaxis.

## Bases de datos: listar y cambiar de una a otra

Una conexión de psql trabaja siempre sobre **una** base. Para ver otra hay que cambiar de base; no basta con consultarla.

| Comando | Qué hace |
| --- | --- |
| `\l` | Lista las bases de datos, con propietario y codificación |
| `\l+` | Igual, con el tamaño de cada una |
| `\c nombre_base` | Cambia a otra base (`\connect`) |
| `\c nombre_base otro_usuario` | Cambia de base y de usuario a la vez |
| `\conninfo` | Comprueba en qué base y con qué usuario estás |
| `SELECT current_database(), current_user;` | Lo mismo, como consulta |
| `CREATE DATABASE nueva;` | Crea una base |
| `ALTER DATABASE vieja RENAME TO nueva;` | Renombra una base (nadie puede estar conectado a ella) |
| `DROP DATABASE nombre;` | Borra una base. **Sin vuelta atrás**: haz copia antes |

Para listar las bases sin entrar a ninguna: `psql -U usuario -l`.

## Esquemas y tablas: explorar la estructura

Una base contiene esquemas y cada esquema contiene tablas. Una tabla se nombra `esquema.tabla`; sin esquema, PostgreSQL busca en `public`.

| Comando | Qué hace |
| --- | --- |
| `\dn` | Lista los esquemas |
| `\dt` | Tablas del esquema en uso |
| `\dt esquema.*` | Tablas de un esquema concreto |
| `\dt *.*` | Todas las tablas de todos los esquemas (incluye las del sistema) |
| `\d esquema.tabla` | Columnas, tipos, índices y restricciones de una tabla |
| `\d+ esquema.tabla` | Lo anterior, con tamaños y comentarios |
| `\dv` | Vistas |
| `\di` | Índices |
| `\ds` | Secuencias |
| `\df` | Funciones |
| `\dT` | Tipos de datos definidos |
| `\dx` | Extensiones instaladas (aquí, PostGIS) |
| `\dt+` | Tablas con su tamaño en disco |
| `SHOW search_path;` | Esquemas en los que busca por defecto |
| `SET search_path TO esquema, public;` | Cambia ese orden durante la sesión |

Recuento aproximado de filas de todas las tablas de usuario, con su esquema:

```sql
SELECT schemaname, relname, n_live_tup
FROM pg_stat_user_tables
ORDER BY 1, 2;
```

`n_live_tup` es una estimación de las estadísticas. Para un recuento exacto, `SELECT count(*) FROM esquema.tabla;`.

Si `\dt esquema.*` responde que no encuentra ninguna relación, el esquema no tiene tablas o no existe. Se distingue con `\dn`.

## Roles, permisos y extensiones

| Comando | Qué hace |
| --- | --- |
| `\du` | Lista los roles y sus atributos (superusuario, crear bases, etc.) |
| `\dp esquema.tabla` | Permisos de una tabla (`\z` es equivalente) |
| `\dn+` | Esquemas con sus permisos |
| `\ddp` | Permisos por defecto |
| `\dx` | Extensiones instaladas |
| `SELECT postgis_full_version();` | Comprueba que PostGIS responde |
| `SELECT version();` | Versión de PostgreSQL |

Roles y contraseñas, con cuidado: en las sentencias de abajo, el texto entre `< >` es un valor que pones tú.

| Sentencia | Qué hace |
| --- | --- |
| `CREATE ROLE <rol> LOGIN PASSWORD '<clave>';` | Crea un rol que puede conectar |
| `ALTER ROLE <rol> PASSWORD '<clave_nueva>';` | Cambia la contraseña de un rol |
| `ALTER ROLE <rol> NOLOGIN;` | Impide que un rol vuelva a conectar, sin borrarlo |
| `GRANT SELECT ON ALL TABLES IN SCHEMA <esquema> TO <rol>;` | Da lectura sobre un esquema |
| `REVOKE ALL ON SCHEMA <esquema> FROM <rol>;` | Retira permisos |
| `DROP ROLE <rol>;` | Borra un rol, tras documentar y cuando ya no se necesite |

Un rol con `rolsuper` en `\du` puede hacerlo casi todo en el servidor. La aplicación no debería conectar con uno.

## Consultas de diagnóstico y seguridad

Todas son de solo lectura.

| Qué quiero saber | Consulta |
| --- | --- |
| Quién está conectado y qué ejecuta | `SELECT usename, client_addr, state, query_start, left(query,80) FROM pg_stat_activity;` |
| Roles con privilegios altos | `SELECT rolname, rolsuper, rolcreaterole, rolcanlogin FROM pg_roles ORDER BY 1;` |
| Reglas de acceso (`pg_hba.conf`) | `SELECT * FROM pg_hba_file_rules;` |
| En qué direcciones escucha | `SHOW listen_addresses;` |
| Qué sentencias se registran | `SHOW log_statement;` |
| Tamaño de cada base | `SELECT datname, pg_size_pretty(pg_database_size(datname)) FROM pg_database;` |
| Tamaño de cada tabla | `SELECT relname, pg_size_pretty(pg_total_relation_size(oid)) FROM pg_class WHERE relkind='r' ORDER BY pg_total_relation_size(oid) DESC LIMIT 10;` |
| Hora y versión del servidor | `SELECT now(), version();` |

Desde la shell, sin entrar en psql, los registros del contenedor de la base de datos:

```bash
docker logs geoportal-db 2>&1 | grep -E 'FATAL|ERROR|DROP|ALTER|TRUNCATE|connection authorized'
```

Señales de manipulación que conviene comprobar: tablas o esquemas que nadie creó (por ejemplo en `public`), tablas con 0 filas que deberían tener datos, roles nuevos con `rolsuper`, y conexiones desde direcciones inesperadas.

## Ejecutar scripts, exportar y copias

Dentro de psql:

| Comando | Qué hace |
| --- | --- |
| `\i fichero.sql` | Ejecuta un script SQL |
| `\o fichero.txt` | Envía los resultados a un fichero (`\o` solo, vuelve a la pantalla) |
| `\copy tabla TO 'fichero.csv' CSV HEADER` | Exporta una tabla a CSV desde el cliente |
| `\copy tabla FROM 'fichero.csv' CSV HEADER` | Importa un CSV a una tabla |

Desde la shell, con `pg_dump` y `pg_dumpall`. Con Docker se ejecutan dentro del contenedor y la salida se guarda en el host:

```bash
# Copia de una base (formato SQL, comprimida)
docker exec geoportal-db pg_dump -U <usuario> <base> | gzip > copia_$(date +%F_%H%M).sql.gz

# Copia de roles y permisos (no van en pg_dump)
docker exec geoportal-db pg_dumpall -U <usuario> --globals-only > roles.sql

# Restaurar en una base nueva (nunca sobre la dañada)
docker exec geoportal-db createdb -U <usuario> <base>_restaurada
zcat copia.sql.gz | docker exec -i geoportal-db psql -U <usuario> -d <base>_restaurada

# Comprobar el contenido de una copia antes de restaurarla
zcat copia.sql.gz | head -40
zcat copia.sql.gz | grep -c '^COPY'
```

Una copia mucho más pequeña que las anteriores suele haberse hecho sobre datos ya dañados. Tras restaurar, compara los recuentos de filas con lo esperado y comprueba `SELECT postgis_full_version();`.

## Errores frecuentes

| Mensaje | Causa habitual | Qué hacer |
| --- | --- | --- |
| `role "postgres" does not exist` | El superusuario se llama de otro modo | Mirar `POSTGRES_USER` en las variables del contenedor |
| `syntax error at or near "..."` | Errata en la sentencia (`form` por `from`) o consulta mal construida | Releer la sentencia; si viene de una aplicación, revisar cómo arma el SQL |
| `relation "x.y" does not exist` | La tabla no existe, o estás en otra base o esquema | `\conninfo`, `\dn`, `\dt esquema.*` |
| `permission denied for table/schema` | El rol existe pero no tiene permiso | `\dp esquema.tabla` y `\du` |
| `database "x" does not exist` | Nombre mal escrito o base inexistente | `\l` |
| `FATAL: password authentication failed` | Contraseña errónea o regla de `pg_hba.conf` | Comprobar `.env` y `pg_hba_file_rules` |
| `unterminated quoted string` | Comilla sin cerrar en el SQL; con una aplicación delante puede indicar inyección SQL | Revisar el código que concatena la entrada del usuario |
| El prompt cambia a `base-#` o `base(#` | La sentencia no terminó: falta `;` o un paréntesis | Escribir `;` o cancelar con Ctrl+C |
| `psql: command not found` (en el host) | El cliente está solo dentro del contenedor | Usar `docker exec -it contenedor psql ...` |

Truco de lectura del prompt: `base=#` indica sesión de superusuario y `base=>`, rol sin ese privilegio.
