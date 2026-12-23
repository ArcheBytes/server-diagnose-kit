# Cheatsheet de Docker y psql

Dec 23, 2026 · @Sergio Perera

## Docker: estado, registros e inspección

Reúne las órdenes empleadas o propuestas en las conversaciones del proyecto sobre `graf-srv`. Anteponga `sudo` si su usuario no tiene acceso a Docker. Contenedores: `geoportal-web` y `geoportal-db`.

```bash
# Estado y recursos
docker ps -a
docker ps -a --format 'table {{.Names}}\t{{.Image}}\t{{.Status}}\t{{.Ports}}'
docker stats --no-stream
docker system df
docker top <contenedor> -eo pid,ppid,user,ni,pcpu,lstart,cmd
docker images; docker volume ls; docker network ls

# Registros
docker logs --tail 100 -t <contenedor>
docker logs -f --tail 50 <contenedor>                 # en directo; Ctrl+C
docker logs --since 1h -t <contenedor>
docker logs -t <contenedor> 2>&1 | grep -iE 'error|fatal'
journalctl -u docker --since "-1 day" | tail -50

# Inspección
docker diff <contenedor>                              # A añadido, C cambiado, D borrado
docker history <imagen>
docker inspect <contenedor>
docker inspect <c> --format '{{range .Config.Env}}{{println .}}{{end}}'   # muestra contraseñas
docker inspect <c> --format '{{json .Mounts}}'
docker inspect <c> --format '{{json .Config.Cmd}}'
docker inspect <c> --format '{{.Config.User}} {{.HostConfig.Privileged}} {{.State.ExitCode}} {{.State.OOMKilled}} {{.RestartCount}}'
docker inspect <c> --format '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}'
docker inspect <c> --format '{{index .Config.Labels "com.docker.compose.project.working_dir"}}'
docker inspect <c> --format '{{index .Config.Labels "com.docker.compose.service"}}'
```

Para guardar evidencias de todos los contenedores, como `root` (`sudo -i`):

```bash
for c in $(docker ps -aq); do
  docker logs -t $c > logs_$c.txt 2>&1
  docker diff $c > diff_$c.txt
  docker inspect $c > inspect_$c.json
done
```

## Docker: entrar, copiar, reconstruir y red

```bash
# Entrar y ejecutar
docker exec -it geoportal-web sh
docker exec -it geoportal-db bash
docker exec geoportal-web id
docker exec geoportal-web printenv DB_PASSWORD                        # muestra la contraseña
docker exec geoportal-db printenv POSTGRES_USER POSTGRES_DB
docker exec geoportal-web sed -n '1,70p' /app/app.py
docker exec geoportal-web sh -c "tr '\0' ' ' < /proc/1/cmdline; echo"
docker exec -i geoportal-web bash < routes.sh        # script del servidor, ejecutado DENTRO del contenedor
bash routes.sh                                       # el mismo, ejecutado FUERA, en el propio servidor
sudo bash /root/restaurar-callejero.sh               # fuera, con privilegios de root

# Copiar ficheros y aplicar un cambio provisional
docker cp geoportal-web:/app/app.py ~/app.py
docker cp ~/app.py geoportal-web:/app/app.py
docker cp geoportal-db:/tmp/.pg_update.sh ~/pg_update.sh.evidencia   # no lo ejecute
docker restart geoportal-web

# Compose (en la carpeta del proyecto, /opt/geoportal)
docker compose config
docker compose up -d
docker compose up -d --build <servicio>
docker compose up -d --force-recreate --no-deps <servicio>

# Puertos y cortafuegos
docker port geoportal-db
iptables -S DOCKER-USER
iptables -I DOCKER-USER -s <ip> -j DROP     # deshacer: -D en lugar de -I
iptables -I DOCKER-USER -d <ip> -j DROP
```

- Guarde registros e inspección **antes** de recrear un contenedor, porque se pierden.
- Lo copiado con `docker cp` desaparece al recrear el contenedor: corrija también el original del proyecto.

## psql: conexión y exploración

El superusuario de `graf-srv` es `sigadmin` (no existe `postgres`) y la base, `geodata`. La primera orden lee ambos datos del propio contenedor.

```bash
docker exec -it geoportal-db sh -c 'psql -U "$POSTGRES_USER" -d "$POSTGRES_DB"'
docker exec -it geoportal-db psql -U <usuario> -d <base>
docker exec -it geoportal-db psql -U <usuario> -l
docker exec geoportal-db psql -U <usuario> -d postgres -c '\l'
docker exec geoportal-db sh -c 'psql -U "$POSTGRES_USER" -d geodata -c "\du" -c "\l"'
```

| Dentro de psql | Qué hace |
| --- | --- |
| `\conninfo` | Usuario y base de la sesión |
| `\l` · `\c base` | Lista las bases · cambia de base |
| `\dn` | Esquemas |
| `\dt *.*` · `\dt esquema.*` | Todas las tablas · las de un esquema |
| `\d esquema.tabla` | Columnas, índices y restricciones |
| `\d esquema.*` · `\df esquema.*` | Relaciones · funciones de un esquema |
| `\du` · `\dx` · `\dp esquema.tabla` | Roles · extensiones · permisos |
| `\x` | Vista expandida |
| `\i f.sql` · `\o f.txt` | Ejecuta un script · vuelca la salida a un fichero |
| `\copy tabla TO 'f.csv' CSV HEADER` | Exporta a CSV (`FROM` importa) |
| `\q` | Salir |

```sql
SELECT * FROM base.islas LIMIT 10;
SELECT count(*) FROM redes.observaciones_meteo;

SELECT schemaname, tablename FROM pg_tables
WHERE schemaname NOT IN ('pg_catalog','information_schema') ORDER BY 1, 2;

SELECT column_name, data_type, is_nullable FROM information_schema.columns
WHERE table_schema = 'base' AND table_name = 'municipios' ORDER BY ordinal_position;
```

## psql: diagnóstico e intrusión

Consultas de lectura:

```sql
SELECT now(), version(), postgis_full_version();
SELECT schemaname, relname, n_live_tup FROM pg_stat_user_tables ORDER BY 1, 2;   -- recuento estimado
SELECT rolname, rolsuper, rolcreaterole, rolcanlogin FROM pg_roles ORDER BY 1;
SELECT * FROM pg_hba_file_rules;
SHOW listen_addresses;
SHOW log_statement;
SELECT name, setting, source, sourcefile, sourceline FROM pg_settings WHERE name = 'max_connections';

-- Quién está conectado
SELECT pid, usename, client_addr, state, backend_start, state_change, query FROM pg_stat_activity;

-- Quién acapara las conexiones
SELECT usename, client_addr, state, count(*), min(backend_start) AS desde
FROM pg_stat_activity WHERE backend_type = 'client backend'
GROUP BY usename, client_addr, state ORDER BY count(*) DESC;

-- Tamaño de las bases
SELECT datname, pg_size_pretty(pg_database_size(datname)) FROM pg_database;
```

Órdenes que **modifican**; úselas solo con las evidencias ya guardadas:

```sql
ALTER ROLE <rol> NOLOGIN;
SELECT pg_terminate_backend(pid) FROM pg_stat_activity
 WHERE pid <> pg_backend_pid() AND (usename = '<rol>' OR client_addr = '<ip>');
SET log_statement = 'none';        -- antes de cambiar una clave, para que no quede registrada
ALTER ROLE <rol> PASSWORD '...';
DROP ROLE <rol>;
```

Rastreo en los registros, desde la terminal:

```bash
docker logs -t geoportal-db 2>&1 | grep -iE 'statement:.*(drop|truncate|delete|alter|update|insert|create|grant|copy)'
docker logs -t geoportal-db 2>&1 | grep -iE -A3 'from program|cmd_exec'
docker logs -t geoportal-db 2>&1 | grep -F '[<pid>]'          # toda una sesión
docker logs -t geoportal-db 2>&1 | grep -F '<ip>'
docker logs -t geoportal-db 2>&1 | grep -c 'password authentication failed'
```

## Copias y restauración

Restaure siempre en una base aparte, nunca encima de la dañada.

```bash
# Comprobar la copia
gzip -t copia.sql.gz
zcat copia.sql.gz | head -40
zcat copia.sql.gz | grep -c '^COPY'
cat copia.dump | docker exec -i geoportal-db pg_restore -l     # formato -Fc

# Crear una copia y guardar los roles
docker exec geoportal-db pg_dump -U <usuario> <base> | gzip > copia_$(date +%F_%H%M).sql.gz
docker exec geoportal-db pg_dumpall -U <usuario> --globals-only > roles.sql

# Restaurar en una base nueva
docker exec geoportal-db createdb -U <usuario> <base>_restaurada
zcat copia.sql.gz | docker exec -i geoportal-db psql -v ON_ERROR_STOP=1 -U <usuario> -d <base>_restaurada

# Extraer solo las tablas perdidas e importarlas
docker exec geoportal-db pg_dump -U <usuario> -d <base>_restaurada -t esquema.tabla > tablas.sql
docker exec -i geoportal-db psql -v ON_ERROR_STOP=1 --single-transaction -U <usuario> -d <base> < tablas.sql
```

Para sustituir la base entera, conéctese a `postgres` y conserve la dañada como evidencia:

```sql
SELECT pg_terminate_backend(pid) FROM pg_stat_activity WHERE datname='<base>' AND pid <> pg_backend_pid();
ALTER DATABASE <base> RENAME TO <base>_danada;
ALTER DATABASE <base>_restaurada RENAME TO <base>;
```

Cuando todo esté verificado, puede borrar la base temporal. El borrado no tiene vuelta atrás:

```sql
DROP DATABASE IF EXISTS <base_temporal>;
```
