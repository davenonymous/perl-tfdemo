# NAME

Games::TF2::Server - Follow a Team Fortress 2 server live

# SYNOPSIS

```perl
use v5.26;
use Object::Pad;
use Games::TF2::Server::SourceTV;

class My::Health :does(Games::TF2::Server::Handler) {
        method on_entity_frame ($frame) {
                say $frame->tick, ': ', join ' ', map { $_->index . '=' . $_->props->{m_iHealth} } grep { $_->present } $frame->entities;
        }
        method on_chat ($chat) {
                say $chat->from, ': ', $chat->text;
        }
}

my $server = Games::TF2::Server::SourceTV->new(
        address => '192.168.1.10:27020',    # tv_port
        tables  => 'server.dem',            # a demo the server recorded
);
$server->subscribe( entity_class => 'CTFPlayer', prop => 'm_iHealth', 'chat' );
$server->run( My::Health->new );      # until disconnected

# Or poll yourself:
while ( $server->phase ne 'disconnected' ) {
        foreach my $event ( $server->poll(100) ) {
                say ref $event, ' at tick ', $event->tick;
        }
}
```

# DESCRIPTION

Games::TF2::Server connects to a running Team Fortress 2 server and
follows the game as it happens, with libtfnet, the live connections of
libtfdemo (its C API `tfnet.h`). It builds the same state a demo does,
so the state readers of [Games::TF2::Demo](https://metacpan.org/pod/Games%3A%3ATF2%3A%3ADemo) work on it too, and stays
connected through level changes.

It is the base of the two kinds of connection, which are made with their
own classes:

- [Games::TF2::Server::SourceTV](https://metacpan.org/pod/Games%3A%3ATF2%3A%3AServer%3A%3ASourceTV)

    A spectator on the server's SourceTV port (`tv_port`). Any server with
    SourceTV, also one on the internet.

- [Games::TF2::Server::Player](https://metacpan.org/pod/Games%3A%3ATF2%3A%3AServer%3A%3APlayer)

    A player on the game port of a server on `sv_lan 1`: it takes a slot,
    can move, look, shoot and answer the server's cvar queries. Only private
    addresses are allowed (the LAN guard).

A connection reports nothing unless subscribed to
(["subscribe"](#subscribe)); the state is kept either way. Nothing happens between
calls: the connection receives, answers the server and sends only while
["poll"](#poll) or ["run"](#run) runs, so poll often (the server drops a client that
stays silent).

# CONSTRUCTOR

Both classes take these named arguments and connect at once, waiting for
the handshake. A failure throws [Games::TF2::Demo::Error](https://metacpan.org/pod/Games%3A%3ATF2%3A%3ADemo%3A%3AError):
`Rejected` with the server's reason, `Timeout` without an answer,
`Network` when the address does not resolve, `Argument` for options
that cannot work.

- address

    Required: `host:port`. A host name's IPv4 addresses are tried first. A
    server ignores packets from 127.0.0.1: use the machine's own address.

- tables

    Required: the path of a demo of the same server build (one it recorded
    with `tv_record`), for the server's send tables.

- name

    The client's name.

- version

    The game version to connect with; asked of the server when not given.

- password

    The server's password: `sv_password` for a player, `tv_password` for
    SourceTV.

- user\_info

    A hash reference of client cvars sent to the server at every signon
    (`cl_updaterate`, `cl_interp`, ...); `cl_cmdrate` sets how often
    packets go out. A cvar query without an answer of its own is answered
    with its value.

- cvar\_answers

    A hash reference of how the server's cvar queries are answered, see
    ["CVAR ANSWERS"](#cvar-answers).

- connect\_timeout, silence\_timeout

    How long the handshake may take and how long the server may stay silent,
    in milliseconds (defaults 10000 and 30000), each from 1 to 86400000.
    During a signon the server may stay silent for 300 seconds at least.

- entities, temp\_entities, sounds

    What the state decodes, true or false; the defaults of the C API.

# METHODS

## poll

```perl
my @events = $server->poll($milliseconds);
```

Waits up to `$milliseconds` (0 to 86400000) for the server, handles
what it sends, sends what is due and returns the events since the last
poll, as objects of the classes of ["EVENTS"](#events). It returns early once
events are ready. After the `Disconnected` event, a poll throws
`State`.

## run

```perl
$server->run($handler);
```

Polls until the connection ends and hands every event to the method of
the handler, an object that does [Games::TF2::Server::Handler](https://metacpan.org/pod/Games%3A%3ATF2%3A%3AServer%3A%3AHandler), that
gets it; returns the server after the `Disconnected` event. A handler
ends it with ["disconnect"](#disconnect). When a handler's method throws, the rest of
that poll's events are dropped and `run` throws the exception as it
was.

## address

The address the connection was made to.

## phase

`signon` (connected, receiving the server's state), `in_game` (the
signon is complete, frames arrive) or `disconnected` (for good).

## version

The game version connected with.

## stats

The statistics now, a [Games::TF2::Server::Stats](https://metacpan.org/pod/Games%3A%3ATF2%3A%3AServer%3A%3AStats).

## send\_command

```perl
$server->send_command('say hi');
```

Runs a console command on the server as this client's, sent reliably
with the next packet. Returns the server.

## set\_cvar\_answer

```perl
$server->set_cvar_answer( sv_cheats => '0' );
```

How the server's queries of a cvar are answered from now on, as in
["CVAR ANSWERS"](#cvar-answers). Returns the server.

## silence

```perl
$server->silence(5000);
```

Sends nothing at all for that many milliseconds (1 to 86400000): no
packet, neither ticks nor user commands nor a disconnect's last packet;
then carries on with what was queued. Polling goes on receiving, and
the server's silence counts only from the end of it. Another call starts
the silence again. Returns the server.

## disconnect

```perl
$server->disconnect('done');
```

Ends the connection with a reason the server gets; the next poll
reports it (`Disconnected` with the cause `local`). Returns the
server.

## subscribe, unsubscribe

```perl
$server->subscribe( entity_class => 'CTFPlayer', prop => 'm_iHealth', prop => 'm_vecOrigin' );
$server->subscribe( 'chat', 'menus', event => 'player_death', stats => 5000 );
$server->unsubscribe( 'chat', 'stats' );
```

What the connection reports. Each takes a list of subscriptions; those
with a value are followed by it. Both return the server.

```
Subscription           Reports
---------------------  -------------------------------------------------
entity => $index       the entity at the index in every EntityFrame
entity_class => $name  every entity of the class in every EntityFrame
self                   a player's own entity in every EntityFrame
prop => $name          the property ("name" or "table.name") of those
                       entities; m_vecOrigin, m_angRotation and
                       m_flSimulationTime while none is subscribed
events                 every GameEvent
event => $name         the GameEvents of the name
user_messages          UserMessage
chat                   Chat
menus                  Menu
convars                Convars
prints                 Print
cvar_queries           CvarQuery
stats => $ms           Stats every $ms milliseconds (unsubscribe: stats)
```

A name subscribed while all events are changes nothing; unsubscribing
one name then throws `Argument`: unsubscribe `events` and subscribe
the wanted names. `self` throws `State` on a SourceTV connection.

## simulation\_tick

```perl
my $tick = Games::TF2::Server->simulation_tick( $value, $server_tick, $entity_index );
```

The server tick of a property encoded against the tick count
(`m_flSimulationTime`, `m_flAnimTime`) at a server tick for an entity,
as the client decodes it. A class method.

## entity, game\_state, players, player\_by\_entity, player\_by\_user\_id, string\_tables, string\_table, server\_info

The state the server's messages built, as it is after the last poll:
see [Games::TF2::Demo::StateReader](https://metacpan.org/pod/Games%3A%3ATF2%3A%3ADemo%3A%3AStateReader).

# EVENTS

Each event is an object of a class that does
[Games::TF2::Server::Event](https://metacpan.org/pod/Games%3A%3ATF2%3A%3AServer%3A%3AEvent) (its `tick`) and is a copy:

```
Class                                     Handler method    Subscription
----------------------------------------  ----------------  --------------
Games::TF2::Server::Event::ServerInfo     on_server_info    always
Games::TF2::Server::Event::InGame         on_in_game        always
Games::TF2::Server::Event::LevelChange    on_level_change   always
Games::TF2::Server::Event::Disconnected   on_disconnected   always
Games::TF2::Server::Event::EntityFrame    on_entity_frame   entities
Games::TF2::Server::Event::GameEvent      on_game_event     events, event
Games::TF2::Server::Event::UserMessage    on_user_message   user_messages
Games::TF2::Server::Event::Chat           on_chat           chat
Games::TF2::Server::Event::Menu           on_menu           menus
Games::TF2::Server::Event::Convars        on_convars        convars
Games::TF2::Server::Event::Print          on_print          prints
Games::TF2::Server::Event::Stats          on_stats          stats
Games::TF2::Server::Event::CvarQuery      on_cvar_query     cvar_queries
```

# CVAR ANSWERS

The server asks a client for the values of cvars. An answer is either a
value, or an array reference of a status and, for the status `value`,
the value:

```perl
cvar_answers => {
        sv_cheats       => '0',                  # the value 0
        mat_dxlevel     => [ value => '95' ],    # the same, long
        cl_fake         => ['not_found'],        # no cvar of that name
        some_command    => ['not_valid'],        # a command, no cvar
        rcon_password   => ['protected'],        # may not be queried
        slow_answer     => ['unanswered'],       # no answer at all
}
```

A cvar with neither an answer nor `user_info` is answered `not_found`.

# NUMBERS AND STRINGS

Values are as in [Games::TF2::Demo](https://metacpan.org/pod/Games%3A%3ATF2%3A%3ADemo): strings the server sends are
character strings decoded from UTF-8, properties as in
["PROPERTIES" in Games::TF2::Demo](https://metacpan.org/pod/Games%3A%3ATF2%3A%3ADemo#PROPERTIES). Strings sent to the server (names,
commands, passwords) are encoded as UTF-8.

# THREADS

A connection belongs to the thread that made it; a new thread does not
get a copy.

# SEE ALSO

[Games::TF2::Demo](https://metacpan.org/pod/Games%3A%3ATF2%3A%3ADemo), [Games::TF2::Server::SourceTV](https://metacpan.org/pod/Games%3A%3ATF2%3A%3AServer%3A%3ASourceTV),
[Games::TF2::Server::Player](https://metacpan.org/pod/Games%3A%3ATF2%3A%3AServer%3A%3APlayer), and libtfnet's C API in
[tf-demo-parser-cpp](https://github.com/davenonymous/tf-demo-parser-cpp/blob/main/docs/c-api/network.md).

# AUTHOR

davenonymous <perl@davenonymous.com>

# COPYRIGHT AND LICENSE

Copyright 2026 davenonymous

This library is free software; you can redistribute it and/or modify it under
the same terms as Perl itself.
