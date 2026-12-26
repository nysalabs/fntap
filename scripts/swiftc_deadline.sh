#!/bin/bash
# Общий дедлайн swiftc для build.sh и tests/run.sh: своей группы процессов
# хватает, чтобы по alarm группе послать TERM, через 2 с KILL. `timeout`
# в macOS нет, а зависший swiftc без прогресса держит сессию часами.
# Подключается: . ./scripts/swiftc_deadline.sh  (из корня репозитория)
swiftc_with_deadline() {
  local limit="$1"; shift
  local label rc=0
  if [ $((limit % 60)) -eq 0 ]; then label="$((limit / 60)) мин"; else label="${limit} с"; fi
  perl -e '
    use POSIX ();
    use Errno qw(EINTR);
    my $limit = shift @ARGV;
    my $pid = fork();
    exit 127 unless defined $pid;
    if ($pid == 0) { POSIX::setpgid(0, 0); exec @ARGV; exit 127; }
    POSIX::setpgid($pid, $pid);
    my $timed_out = 0;
    local $SIG{ALRM} = sub {
      $timed_out = 1;
      kill "TERM", -$pid;
      sleep 2;
      kill "KILL", -$pid;
    };
    alarm $limit;
    my $r;
    do { $r = waitpid($pid, 0); } while ($r == -1 && $! == EINTR);
    my $status = $?;
    alarm 0;
    exit 142 if $timed_out;
    exit($status >> 8) if (($status & 127) == 0);
    exit(128 + ($status & 127));
  ' -- "$limit" "$@" || rc=$?
  if [ "$rc" -eq 142 ]; then
    echo "сборка зависла: swiftc без прогресса ${label}" >&2
    return 1
  fi
  return "$rc"
}
