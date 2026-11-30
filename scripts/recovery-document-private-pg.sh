#!/usr/bin/env bash
# Only the digest-bound, network-none, local UID999 synthetic container runs this.
set +x
set -Eeuo pipefail
umask 077
export LC_ALL=C TZ=UTC
refuse() { printf '%s\n' "private-pg: $1" >&2; exit 1; }
[[ $# == 0 && $(id -u) == 999 && $(id -g) == 999 ]] || refuse 'effective identity'
set -- /sys/class/net/*
[[ $# == 1 && $1 == /sys/class/net/lo ]] || refuse 'isolated network'
awk '$5 == "/" && $6 ~ /(^|,)ro(,|$)/ {good=1} END{exit !good}' /proc/self/mountinfo ||
  refuse 'read-only runtime'
awk '/^NoNewPrivs:/{if($2==1)n=1} /^CapEff:/{if($2 ~ /^0+$/)c=1} END{exit !(n&&c)}' /proc/self/status ||
  refuse 'no extra privileges'

TOOLS=(initdb pg_ctl postgres psql pg_dump pg_restore createdb)
bin=/usr/lib/postgresql/17/bin
for t in "${TOOLS[@]}"; do
  [[ -x $bin/$t && $(realpath -e "$bin/$t") == "$bin/$t" &&
     $("$bin/$t" --version) == "$t (PostgreSQL) 17.12 (Debian 17.12-1.pgdg12+1)" ]] ||
    refuse 'digest-bound tool versions'
done

work=$(mktemp -d /tmp/eduverse-doc.XXXXXXXX)
declare -a stops=()
complete=0
packet=
clean() {
  local code=$? which p stopped=1
  trap - EXIT
  trap '' INT TERM HUP
  for ((which=${#stops[@]}-1; which>=0; which--)); do
    p=${stops[which]}
    if [[ -f $work/$p/data/postmaster.pid ]]; then
      timeout -k 2s 16s "$bin/pg_ctl" -D "$work/$p/data" -m fast -w -t 12 stop >"$work/stop" 2>&1 ||
        stopped=0
    fi
    [[ ! -e $work/$p/data/postmaster.pid &&
       ! -e $work/$p/s/.s.PGSQL.54917 && ! -e $work/$p/s/.s.PGSQL.54918 ]] || stopped=0
  done
  if ((stopped==1)) && rm -rf -- "$work" && [[ ! -e $work && ! -L $work ]] && ((code==0 && complete==1)); then
    # Private bounded attach lane only, never workflow log output. Packet
    # consists solely of the ciphertext and reviewed non-secret metadata.
    printf '%s\n' 'pg-archive-cleaned-v1' "$packet"
  else
    echo 'private-pg: operation or cleanup refused' >&2
    ((code != 0)) || code=1
  fi
  exit "$code"
}
trap clean EXIT
trap 'exit 1' INT TERM HUP
export HOME=$work TMPDIR=$work PGCONNECT_TIMEOUT=5
admin=synth_doc_admin
app=edu_app
src=synth_doc_source
dst=synth_doc_target
one=31000000-0000-4000-8000-000000000001
two=31000000-0000-4000-8000-000000000002
case_id=31000000-0000-4000-8000-000000000004
doc=31000000-0000-4000-8000-000000000005
version=pblob:31000000-0000-4000-8000-000000000006
random_hex() { od -An -N24 -tx1 /dev/urandom | tr -d ' \n'; }
port() { if [[ $1 == source ]]; then printf 54917; else [[ $1 == target ]] && printf 54918; fi; }
conn() {
  local topology=$1 role=$2 db=$3; shift 3
  [[ $topology == source || $topology == target ]] || refuse 'exact target'
  [[ $role == "$admin" || $role == "$app" ]] || refuse 'exact role'
  [[ $db == postgres || ( $topology == source && $db == "$src" ) || ( $topology == target && $db == "$dst" ) ]] ||
    refuse 'exact database'
  PGPASSFILE="$work/$topology/pgpass" timeout -k 2s 35s "$bin/psql" -XqAtw -F $'\t' -v ON_ERROR_STOP=1 \
    -h "$work/$topology/s" -p "$(port "$topology")" -U "$role" -d "$db" "$@"
}
run_cluster() {
  local p=$1 port_num admin_password app_password sock data observed
  port_num=$(port "$p")
  mkdir -m 0700 -- "$work/$p" "$work/$p/s"
  sock="$work/$p/s"
  data="$work/$p/data"
  admin_password=$(random_hex)
  app_password=$(random_hex)
  [[ $admin_password =~ ^[a-f0-9]{48}$ && $app_password =~ ^[a-f0-9]{48}$ && $admin_password != "$app_password" ]] ||
    refuse 'ephemeral role bootstrap'
  printf '%s\n' "$admin_password" >"$work/$p/init-password"
  printf '%s:%s:*:%s:%s\n%s:%s:*:%s:%s\n' "$sock" "$port_num" "$admin" "$admin_password" \
    "$sock" "$port_num" "$app" "$app_password" >"$work/$p/pgpass"
  timeout -k 2s 35s "$bin/initdb" --auth-local=scram-sha-256 --auth-host=reject --no-locale --encoding=UTF8 \
    --no-instructions --username="$admin" --pwfile="$work/$p/init-password" -D "$data" >"$work/init" 2>&1 ||
    refuse 'private cluster initialization'
  rm -- "$work/$p/init-password"
  unset admin_password
  stops+=("$p")
  timeout -k 3s 30s "$bin/pg_ctl" -D "$data" -l "$work/$p/server" -w -t 18 -o \
    "-c listen_addresses='' -c port=$port_num -c unix_socket_directories='$sock' -c unix_socket_permissions=0700 -c shared_buffers=16MB -c max_connections=20" \
    start >"$work/start" 2>&1 || refuse 'private Unix-only cluster startup'
  observed=$(conn "$p" "$admin" postgres -c "select inet_server_addr() is null and inet_server_port() is null
     and current_setting('listen_addresses')='' and current_setting('server_version_num')='170012'
     and current_setting('unix_socket_permissions')='0700'
     and current_setting('data_directory')='$data' and current_setting('unix_socket_directories')='$sock';" 2>"$work/error") ||
    refuse 'effective database topology'
  [[ $observed == t && -S $sock/.s.PGSQL.$port_num &&
     $(stat -c '%a:%u' "$sock/.s.PGSQL.$port_num") == 700:999 ]] || refuse 'effective database topology'
  SYNTHETIC_APP_PASSWORD="$app_password" conn "$p" "$admin" postgres >"$work/setup" 2>&1 <<'SQL' ||
\getenv pass SYNTHETIC_APP_PASSWORD
create role edu_app login nosuperuser nocreatedb nocreaterole noreplication nobypassrls password :'pass';
SQL
    refuse 'synthetic ordinary role bootstrap'
}

[[ -f /reviewed/envelope && ! -L /reviewed/envelope && $(wc -c </reviewed/envelope) -le 300 &&
   $(wc -l </reviewed/envelope) == 1 ]] || refuse 'bounded encrypted input'
IFS=$'\t' read -r b_case b_ver b_sha b_size b_type b_nonce b_data overflow </reviewed/envelope ||
  refuse 'bounded encrypted input'
[[ $b_case == "$case_id" && $b_ver == "$version" && $b_sha =~ ^[a-f0-9]{64}$ && $b_size == 10 &&
   $b_type == image/png && $b_nonce =~ ^[a-f0-9]{24}$ && $b_data =~ ^[a-f0-9]{52}$ && -z $overflow ]] ||
  refuse 'exact synthetic envelope tuple'
run_cluster source
run_cluster target
for position in 1 2; do
  left=$(awk -F: -v row="$position" 'NR==row{print $5}' "$work/source/pgpass")
  right=$(awk -F: -v row="$position" 'NR==row{print $5}' "$work/target/pgpass")
  [[ $left =~ ^[a-f0-9]{48}$ && $right =~ ^[a-f0-9]{48}$ && $left != "$right" ]] ||
    refuse 'independent synthetic credentials'
done
unset left right
new_db() {
  local p=$1 db=$2
  PGPASSFILE="$work/$p/pgpass" timeout -k 2s 12s "$bin/createdb" -h "$work/$p/s" -p "$(port "$p")" \
    -U "$admin" -w --template=template0 "$db" >"$work/create" 2>&1 || refuse 'fresh template0 database'
}
new_db source "$src"
new_db target "$dst"
empty=$(conn target "$admin" "$dst" -c "select to_regclass('public.admission_document_blob') is null;" 2>"$work/error") ||
  refuse 'empty target check'
[[ $empty == t ]] || refuse 'empty target check'
shopt -s nullglob
mapfile -t files < <(printf '%s\n' /reviewed/migrations/*.sql | sort -V)
[[ ${#files[@]} == 41 ]] || refuse 'frozen migration count'
for f in "${files[@]}"; do
  conn source "$admin" "$src" --single-transaction -f "$f" >"$work/migrate" 2>&1 || refuse 'exact V41 source migration'
done
conn source "$admin" "$src" --single-transaction -f /reviewed/seed.sql >"$work/seed" 2>&1 || refuse 'known synthetic controls'
conn source "$admin" "$src" --single-transaction -f - >"$work/input" 2>&1 <<SQL ||
insert into admission_document(school_id,case_id,id,label,object_key,object_version,sha256,size_bytes,state)
values('$one','$case_id','$doc','Synthetic document','synthetic-only/blob','$version','$b_sha',$b_size,'CLEAN');
insert into admission_document_blob(school_id,document_id,object_version,media_type,nonce,ciphertext)
values('$one','$doc','$version','$b_type',decode('$b_nonce','hex'),decode('$b_data','hex'));
insert into admission_document_verdict(school_id,document_id,event_id,object_version,sha256,verdict)
values('$one','$doc','synthetic-only','$version','$b_sha','CLEAN');
SQL
  refuse 'genuine synthetic ciphertext seed'
scoped() {
  local p=$1 db=$2 scope=$3
  [[ $scope == "$one" || $scope == "$two" || -z $scope ]] || refuse 'exact read scope'
  conn "$p" "$app" "$db" 2>"$work/read.err" <<SQL
begin read only;
set local eduverse.school_id = '$scope';
select d.case_id,d.object_version,d.sha256,d.size_bytes,b.media_type,encode(b.nonce,'hex'),encode(b.ciphertext,'hex')
from admission_document d
join admission_document_blob b on b.school_id=d.school_id and b.document_id=d.id and b.object_version=d.object_version
join school s on s.id=d.school_id and s.active
where d.school_id='$one' and d.id='$doc' and d.case_id='$case_id' and d.state='CLEAN';
commit;
SQL
}
ordinary() {
  local effect
  effect=$(conn "$1" "$app" "$2" 2>"$work/role.err" <<'SQL'
select session_user='edu_app' and current_user='edu_app'
and (select not rolsuper and not rolbypassrls and not rolcreaterole from pg_roles where rolname=session_user)
and (select count(*)=0 from pg_auth_members m join pg_roles r on r.oid=m.member where r.rolname=session_user)
and row_security_active('public.admission_document_blob')
and has_table_privilege('public.admission_document_blob','select')
and has_table_privilege('public.admission_document_blob','insert')
and not has_table_privilege('public.admission_document_blob','update')
and not has_table_privilege('public.admission_document_blob','delete');
SQL
  ) || refuse 'ordinary restored role'
  [[ $effect == t ]] || refuse 'ordinary restored role'
}
ordinary source "$src"
before=$(scoped source "$src" "$one") || refuse 'source scope'
[[ $before == "$(< /reviewed/envelope)" ]] || refuse 'source envelope tuple'
archive=$work/private.dump
PGPASSFILE="$work/source/pgpass" timeout -k 2s 35s "$bin/pg_dump" -h "$work/source/s" -p 54917 -U "$admin" -w \
  --format=custom --file "$archive" "$src" >"$work/dump" 2>&1 || refuse 'private custom archive'
chmod 0400 "$archive"
archive_identity() {
  [[ -f $archive && ! -L $archive && -s $archive && $(stat -c '%a:%u:%h' "$archive") == 400:999:1 &&
     $(wc -c <"$archive") -le 33554432 && $(head -c 5 "$archive") == PGDMP ]] || return 1
  sha256sum "$archive"
  stat -c '%d:%i:%s:%z' "$archive"
}
digest=$(archive_identity) || refuse 'exact private archive identity'
PGPASSFILE="$work/target/pgpass" timeout -k 3s 45s "$bin/pg_restore" -h "$work/target/s" -p 54918 -U "$admin" -w \
  --single-transaction --exit-on-error -d "$dst" "$archive" >"$work/restore" 2>&1 || refuse 'real clean target restore'
[[ $(archive_identity) == "$digest" ]] || refuse 'unchanged private archive'
ordinary target "$dst"
after=$(scoped target "$dst" "$one") || refuse 'restored positive scope'
[[ $after == "$before" ]] || refuse 'restored ciphertext and binding'
foreign=$(scoped target "$dst" "$two") || refuse 'foreign document scope'
unscoped=$(scoped target "$dst" '') || refuse 'missing document scope'
[[ -z $foreign && -z $unscoped ]] || refuse 'foreign and unscoped reads contain rows'
packet=$after
complete=1
