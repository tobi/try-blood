"""Exercise the real terminal, not the --and-keys playback path."""
import errno
import os
import pty
import re
import select
import signal
import subprocess
import sys
import tempfile
import termios
import time


def exercise(binary, path, event):
    # Keep the slave open in the parent for an exact before/after comparison.
    master, slave = pty.openpty()
    before = termios.tcgetattr(slave)
    termios.tcsetwinsize(slave, (24, 80))
    pid = os.fork()
    if not pid:
        os.close(master)
        os.login_tty(slave)
        if isinstance(event, tuple):
            # Leave just stderr, just stdout, or no stdio tty. None of the
            # redirected descriptors may be mistaken for a terminal.
            for number in event:
                with open(os.devnull, 'rb' if number == 0 else 'wb') as dev:
                    os.dup2(dev.fileno(), number)
        if event == 'select':
            os.execlp('bash', 'bash', '-c',
                      'source <("$1" init bash "$2"); try && printf "cwd=%s\\n" "$PWD"',
                      'hook-test', binary, path)
        args = [binary, 'exec', '--path', path]
        try:
            os.execv(binary, args)
        except OSError as exc:
            if exc.errno != errno.ENOEXEC:
                raise
            # Installed APEs need not have a .com suffix.
            with open(binary, 'rb') as program:
                magic = program.read(8)
            if magic != b"MZqFpD='":
                raise
            # Match the shell fallback on Unix without an APE binfmt handler.
            os.execv('/bin/sh', ['/bin/sh', *args])
    seen = bytearray()

    def until(marker):
        start = len(seen)
        deadline = time.monotonic() + 4
        while marker not in seen[start:]:
            remaining = deadline - time.monotonic()
            assert remaining > 0 and select.select([master], [], [], remaining)[0], (event, seen[-300:])
            seen.extend(os.read(master, 65536))

    try:
        until(b'cancel')
        assert b'\x1b[?25l' in seen
        if event == 'scroll':
            # 11 terminal rows - 1 context - 4 chrome = 6 result rows.
            def check_window(first, selected, height=6):
                body = seen.split(b'\x1b[?2026h')[-1]
                plain = re.sub(rb'\x1b\[[0-9;]*[mKJ]', b'', body).decode()
                assert re.findall(r'item(\d+)', plain) == [f'{i:02}' for i in range(first, first + height)], plain
                assert f'›   item{selected:02}' in plain, plain

            termios.tcsetwinsize(slave, (11, 72))
            until(b'cancel')
            check_window(1, 1)
            for n in range(2, 12):
                os.write(master, b'\x1b[B')
                until(b'cancel')
                check_window(max(1, min(n - 4, 5)), min(n, 10))
            for n in range(9, 0, -1):
                os.write(master, b'\x1b[A')
                until(b'cancel')
                check_window(max(1, min(n - 1, 5)), n)
            os.write(master, b'\x1b')
            until(b'\x1b[?25h')
        elif event in ('select', 'direct'):
            termios.tcsetwinsize(slave, (13, 72))
            until(b'cancel')
            # Pasted control keys must not trigger a destructive action.
            os.write(master, b'\x1b[2')
            time.sleep(.065)
            os.write(master, b'00~\x04\rYES\r\x1b[201~')
            until(b'cancel')
            assert b'Delete 1 workspace' not in seen
            os.write(master, b'\x15')  # clear pasted query
            until(b'cancel')
            os.write(master, b'\x1b[6~')
            until(b'cancel')
            assert b'2 / 2' in seen
            os.write(master, b'\x1b[5~')
            until(b'cancel')
            # Split CSI across two writes, then select the older workspace.
            os.write(master, b'\x1b[')
            time.sleep(.005)
            os.write(master, b'B\r')
            until(b'\x1b[?25h')
        else:
            if isinstance(event, tuple):
                time.sleep(.2)  # survive a wait cycle before pressing a key
                os.write(master, b'\x1b[B')
                until(b'2 / 2')
                os.write(master, b'\x1b')
            elif isinstance(event, bytes):
                os.write(master, event)
            else:
                os.kill(pid, event)
            until(b'\x1b[?25h')
        deadline = time.monotonic() + 3
        while True:
            child, status = os.waitpid(pid, os.WNOHANG)
            if child:
                pid = None
                break
            assert time.monotonic() < deadline, 'child did not exit'
            time.sleep(.01)
        while select.select([master], [], [], 0)[0]:
            seen.extend(os.read(master, 65536))
        assert termios.tcgetattr(slave) == before
        assert b'\x1b[?2004h' in seen and b'\x1b[?2004l' in seen
        # Every frame ends its synchronized update; exit does so once more, in
        # case a write failed halfway through one.
        assert seen.count(b'\x1b[?2026l') == seen.count(b'\x1b[?2026h') + 1
        assert seen.count(b'\x1b[?7h') == seen.count(b'\x1b[?7l') + 1
        assert not any(seq in seen for seq in (b'?1049', b'?1047', b'?47h', b'\x1b[H'))
        assert os.waitstatus_to_exitcode(status) == (0 if event in ('select', 'direct') else 1)
        if event == 'select':
            assert b"cwd=" + os.fsencode(path) + b"/older" in seen, seen[-250:]
        elif event == 'direct':
            assert b'# if you can read this' in seen and b'command touch' in seen
            assert os.fsencode(path) + b'/older' in seen, seen[-250:]
        elif not isinstance(event, tuple) or 2 not in event:
            assert b'Cancelled.' in seen
    finally:
        if pid:
            os.kill(pid, signal.SIGKILL)
            os.waitpid(pid, 0)
        os.close(master)
        os.close(slave)


with tempfile.TemporaryDirectory() as root:
    os.mkdir(root + '/older')
    os.utime(root + '/older', (10, 10))
    os.mkdir(root + '/newer')
    for case in ('select', 'direct', (0, 1), (0, 2), (0, 1, 2), b'\x1b', b'\x03', signal.SIGTERM, signal.SIGINT, signal.SIGHUP, signal.SIGQUIT):
        os.utime(root + '/older', (10, 10))
        exercise(sys.argv[1], root, case)
    with tempfile.TemporaryDirectory() as catalog:
        for i in range(1, 11):
            name = f'{catalog}/item{i:02}'
            os.mkdir(name)
            os.utime(name, (100 - i, 100 - i))
        exercise(sys.argv[1], catalog, 'scroll')
    print('Inline PTY: edge scrolling, resize, arrows, Esc, Ctrl-C, TERM, INT, HUP and QUIT OK')

# stdout color, non-interactive activation and redirected snapshot policy.
# Use a tty for stdout/stderr but *not* a controlling terminal: setup must
# never open /dev/tty or wait for a key.
def output(args, env, status=0):
    master, slave = pty.openpty()
    try:
        before = termios.tcgetattr(slave)
        result = subprocess.run(['bash', '-c', '"$@"', 'preview', sys.argv[1], *args],
                                stdin=subprocess.DEVNULL, stdout=slave, stderr=slave,
                                env=env, start_new_session=True, timeout=5)
        assert result.returncode == status
        assert termios.tcgetattr(slave) == before
        seen = bytearray()
        while select.select([master], [], [], 0)[0]:
            seen.extend(os.read(master, 65536))
        assert b'\x1b[H' not in seen and b'?1049' not in seen and b'?25l' not in seen
        return bytes(seen)
    finally:
        os.close(slave)
        os.close(master)


with tempfile.TemporaryDirectory() as home:
    env = dict(os.environ, HOME=home, TERM='xterm-256color', SHELL='/bin/zsh')
    env.pop('NO_COLOR', None)
    for shell in ('zsh', 'bash', 'fish'):
        screen = output([], dict(env, SHELL='/bin/' + shell))
        assert b'command try init ' + shell.encode() in screen, screen
        assert b'\x1b[' in screen and b'\x1b[0m' in screen, screen
    assert not os.path.exists(home + '/src')
    for args, status in [([], 0), (['--help'], 0), (['exec', '--and-exit'], 1)]:
        assert b'\x1b[' in output(args, env, status)
        assert b'\x1b[' not in output(args + ['--no-colors'], env, status)
        assert b'\x1b[' not in output(args, dict(env, NO_COLOR=''), status)
        assert b'\x1b[' not in output(args, dict(env, TERM='dumb'), status)
        assert b'\x1b[' in output(args + ['--color'], dict(env, NO_COLOR='1'), status)
    print('Activation, help and snapshot PTY colors OK')
