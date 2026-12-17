#!/usr/bin/env bash
# check-the-merge-stop-refuses-a-live-turn.sh — stop knows a live turn
#
# The merge of 2026-12-09 17:08 ran a bare pkill on the service and the
# turn that was answering died with it: 7,290 output tokens lost, the
# service dark for 952 seconds.  scripts/service-stop must refuse the
# stop while a turn is open (exit 3, service untouched) and stop when
# the journal holds no open turn.
#
# Control: the sed that neuters the open-turn check turns this check
# red -- the stop would kill through a live turn.
set -u
cd "$(dirname "$0")/../.."
fail=0
fake_service() {
  # Подменный сервис: маркер в cmdline ловится маской остановки; batch-emacs
  # умирает по SIGTERM одним процессом, без детей-сирот — и платформа
  # подменного сервиса теперь та же, что и у настоящего. Дом подменного
  # сервиса едет в его окружении: стоп одного дома не трогает чужой.
  YEAH_ACP_DATA_HOME="$root" emacs -Q --batch --eval '(progn (ignore "yeah-acp-serve-socket")
                                    (sleep-for 5))' &
}

root="$(mktemp -d /tmp/yeah-service-stop-XXXXXX)"
mkdir -p "$root/projects/testproj/sessions"

# §11.33 (второе повторение за день, 2026-12-17): зелёный прогон этой
# проверки сам применял свой контроль и восстанавливал предмет из HEAD
# -- git checkout стирал незакоммиченную работу разработчика до того,
# как она доходила до коммита. Проверка больше не возвращается к HEAD:
# она бережёт собственную копию и восстанавливает из неё, а маркер ниже
# держит грязную строку в предмете от начала до конца -- работа, не
# сданная в коммит, должна пережить проверку.
dirty_marker="# yeah-check-dirty-marker: uncommitted work must survive"
printf '%s\n' "$dirty_marker" >> scripts/service-stop
cp scripts/service-stop "$root/service-stop.pristine"
now="$(date +%Y-%m-%dT%H:%M:%S%z)"
live_journal="$root/projects/testproj/sessions/session-test-live.jsonl"
printf '{"type":"header","schema_version":1,"id":0,"timestamp":"%s","session_id":"session-test-live","cwd":"/tmp"}\n' "$now" > "$live_journal"
printf '{"type":"turn-start","schema_version":1,"id":1,"timestamp":"%s","turn_id":"t1","prompt":"the answer in flight"}\n' "$now" >> "$live_journal"

# Подменный сервис: имя процесса совпадает с маской остановки.
fake_service
fake=$!

# Ход жив: остановка отвечает 3 и сервис не тронут.
if YEAH_ACP_DATA_HOME="$root" ./scripts/service-stop > "$root/stop1.out" 2>&1; then
  echo "the stop killed through a live turn (exit 0)"
  fail=1
elif [ "$(kill -0 "$fake" 2>/dev/null; echo $?)" != "0" ]; then
  echo "the stop killed the service while the turn was live"
  fail=1
elif ! grep -q "live turn would die" "$root/stop1.out"; then
  echo "the refusal does not name the live turn"
  fail=1
fi

# Ход закрыт: та же остановка убивает сервис и отвечает 0.
printf '{"type":"turn-end","schema_version":1,"id":2,"timestamp":"%s","turn_id":"t1","state":"completed"}\n' "$(date +%Y-%m-%dT%H:%M:%S%z)" >> "$live_journal"
decoy_root="$(mktemp -d /tmp/yeah-service-stop-decoy-XXXXXX)"
YEAH_ACP_DATA_HOME="$decoy_root" emacs -Q --batch --eval '(progn (ignore "yeah-acp-serve-socket")
                                    (sleep-for 8))' &
decoy=$!
if ! YEAH_ACP_DATA_HOME="$root" ./scripts/service-stop > "$root/stop2.out" 2>&1; then
  echo "the stop refused a settled turn"
  fail=1
fi
# приманка получает тот же сигнал, что и подмена: TERM доходит не
# мгновенно, и проверка выжидает его оседание, прежде чем спросить
sleep 0.5
if [ "$(kill -0 "$decoy" 2>/dev/null; echo $?)" != "0" ]; then
  echo "the stop killed a service of another data home"
  fail=1
fi
kill "$decoy" 2>/dev/null
wait "$decoy" 2>/dev/null
wait "$fake" 2>/dev/null

# Контроль: нейтрализованная проверка живого хода убивает через ход.
# Предмет контроля восстанавливается из копии проверки, не из git:
# копия несёт и грязный маркер, и чужая работа возвращается как была.
sed -i 's/if \[ -n "\$live" \]; then/if false; then/' scripts/service-stop
printf '{"type":"turn-start","schema_version":1,"id":3,"timestamp":"%s","turn_id":"t2","prompt":"the second answer"}\n' "$(date +%Y-%m-%dT%H:%M:%S%z)" >> "$live_journal"
fake_service
fake2=$!
if YEAH_ACP_DATA_HOME="$root" ./scripts/service-stop >/dev/null 2>&1; then
  : # control bit: the stop killed through a live turn
else
  echo "the control did not bite: the stop still refuses"
  fail=1
fi
kill "$fake2" 2>/dev/null
wait "$fake2" 2>/dev/null
cp "$root/service-stop.pristine" scripts/service-stop

# Грязная работа пережила проверку -- и проверка убирает её за собой.
if ! grep -q "$dirty_marker" scripts/service-stop; then
  echo "the check wiped the uncommitted work of its subject"
  fail=1
fi
sed -i "/${dirty_marker}/d" scripts/service-stop

rm -rf "$root" "$decoy_root"
if [ "$fail" -ne 0 ]; then
  echo "bind: scripts/service-stop must refuse a live turn and stop an idle service"
fi
exit "$fail"
