# NAME

Games::TF2::Server::Rcon - Run console commands on a Team Fortress 2 server over RCON

# SYNOPSIS

```perl
use Games::TF2::Server::Rcon;

my $rcon = Games::TF2::Server::Rcon->new(
        host     => '192.168.1.10',
        port     => 27015,
        password => 'secret',    # the server's rcon_password
);
print $rcon->run('sm exts list');

# In CI, while srcds is still starting:
$rcon = Games::TF2::Server::Rcon->wait_for_server( port => 27015, password => 'secret', seconds => 120 );

my %before = $rcon->set_cvars( sv_cheats => 1, mp_tournament => 1 );
say $rcon->cvar('sv_cheats');
$rcon->set_cvars(%before);

my $status = $rcon->status;
say $status->map, ': ', join ', ', map { $_->name } grep { !$_->bot } $status->players;

my $log = $rcon->listen_log;
$rcon->run('say hello');
while ( my $line = $log->next_line(5) ) {
        say $line->text;
}
```

# DESCRIPTION

A blocking client of the Source RCON protocol over TCP, for tests and
tools that drive a server: it runs console commands and returns their
output, reads and sets cvars, parses `status`, and listens to the server's
live log over UDP ([Games::TF2::Server::Rcon::Log](https://metacpan.org/pod/Games%3A%3ATF2%3A%3AServer%3A%3ARcon%3A%3ALog)). It needs no
compiled code and does not load the XS of [Games::TF2::Demo](https://metacpan.org/pod/Games%3A%3ATF2%3A%3ADemo).

`new` connects and logs in at once and dies when the server cannot be
reached or refuses the password. Commands run one at a time. The output of
a command may span several packets, so the client sends an empty command
after each one and reads until the server answers it: the server answers in
order. Commands go out and answers come back as UTF-8. The output is
decoded once it is whole, so a character cut between two packets stays
intact.

When the server closed the idle connection (a restart, a map change that
dropped it, or ["disconnect"](#disconnect)), the next ["run"](#run) connects and logs in
again, and the log listeners of ["listen\_log"](#listen_log) register again. A command
that fails partway is not repeated, since it may already have run.

Net::RCON does not work with srcds: the server answers a login with an
empty response packet before the auth response, answers can span packets
and exceed 4096 bytes, empty answers are normal, and there is no end
marker.

# CONSTRUCTOR

## new

```perl
my $rcon = Games::TF2::Server::Rcon->new( password => 'secret', port => 27015 );
```

- password

    The server's `rcon_password`. Required.

- host

    The server's host name or address; default `127.0.0.1`.

- port

    The server's TCP port (its `-port`); default 27015.

- timeout

    Seconds, fractions allowed, the client waits for the connection and for
    each part of an answer; default 15. An answer that keeps arriving never
    times out; see the `deadline` of ["run"](#run) for a limit on the whole command.

## wait\_for\_server

```perl
my $rcon = Games::TF2::Server::Rcon->wait_for_server( %arguments_of_new, seconds => 120 );
```

Calls ["new"](#new) until it succeeds, pausing a second between the attempts, for
up to `seconds`. It retries while the server cannot be reached or does not
answer (a Network or Timeout error) and rethrows the last error once the
seconds have passed; a refused password or a wrong argument ends the wait
at once. An attempt that has started may run up to `timeout` seconds past
the end.

# METHODS

## run

```perl
my $output = $rcon->run('sm plugins list');
my $output = $rcon->run( 'changelevel cp_process_final', deadline => 30 );
```

Runs a command and returns everything the server printed for it, also when
the answer spans several packets; an empty string for a command that prints
nothing. Several commands can be joined with `;` as on the console.

The command must not contain a NUL byte and may be at most 4096 bytes as
UTF-8. srcds bans the sender's IP for a command packet larger than
`sv_rcon_maxpacketsize` (1024 bytes by default, the command plus 10) while
`sv_rcon_maxpacketbans` is 1.

`deadline` is the seconds the whole answer may take from sending the
command. When the deadline passes, or the server stays silent for
`timeout` seconds, run throws a Timeout error and closes the connection,
since the answers after it could no longer be matched to their commands.
The next run connects again.

## cvar

```perl
my $value = $rcon->cvar('mp_timelimit');
```

The value of a cvar. Throws an Argument error when the server knows no cvar
of that name.

## set\_cvars

```perl
my %before = $rcon->set_cvars( mp_timelimit => 30, sv_cheats => 1 );
...
$rcon->set_cvars(%before);
```

Sets cvars, one command each in the order of their names, and returns their
values before, so the same call takes them back. Names must be free of
whitespace, quotes and semicolons, values of quotes and line breaks.

## status

```perl
my $status = $rcon->status;
```

The output of the console command `status` as a
[Games::TF2::Server::Rcon::Status](https://metacpan.org/pod/Games%3A%3ATF2%3A%3AServer%3A%3ARcon%3A%3AStatus).

## listen\_log

```perl
my $log = $rcon->listen_log;
my $log = $rcon->listen_log( port => 27500, address => '172.17.0.1' );
```

A [Games::TF2::Server::Rcon::Log](https://metacpan.org/pod/Games%3A%3ATF2%3A%3AServer%3A%3ARcon%3A%3ALog) that receives the server's log over UDP.
It turns the log on (`log on`) and adds its address (`logaddress_add`),
and again after every reconnect of this client.

## disconnect

Closes the connection. A later ["run"](#run) connects again. Returns the client.

## local\_address

This end's IP address of the connection: where the server can reach this
machine, unless there is NAT in between. A State error when not connected.

## host, port, timeout

The arguments of ["new"](#new).

# ERRORS

The client throws the error objects of [Games::TF2::Demo::Error](https://metacpan.org/pod/Games%3A%3ATF2%3A%3ADemo%3A%3AError):

```perl
Argument    a wrong argument, a command the server cannot take, an unknown cvar
Network     cannot connect, send or read; the server closed the connection
Timeout     no answer within timeout seconds, or after the deadline of run
Rejected    the server refused the password (or a log address)
Malformed   a packet no server sends, a status that is no status
State       local_address without a connection, a closed log listener
```

# SEE ALSO

[Games::TF2::Server::Rcon::Log](https://metacpan.org/pod/Games%3A%3ATF2%3A%3AServer%3A%3ARcon%3A%3ALog), [Games::TF2::Server::Rcon::Status](https://metacpan.org/pod/Games%3A%3ATF2%3A%3AServer%3A%3ARcon%3A%3AStatus),
[Games::TF2::Server](https://metacpan.org/pod/Games%3A%3ATF2%3A%3AServer) (following a server live as a SourceTV spectator or
player), [https://developer.valvesoftware.com/wiki/Source\_RCON\_Protocol](https://developer.valvesoftware.com/wiki/Source_RCON_Protocol).

# AUTHOR

davenonymous <perl@davenonymous.com>

# COPYRIGHT AND LICENSE

Copyright 2026 davenonymous

This library is free software; you can redistribute it and/or modify it under
the same terms as Perl itself.
