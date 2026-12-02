# NAME

Games::TF2::Demo - Read Team Fortress 2 demos

# SYNOPSIS

```perl
use v5.26;
use Object::Pad;
use Games::TF2::Demo;

class My::Kills :does(Games::TF2::Demo::Handler) {
        method on_game_event ($event) {
                return unless $event->name eq 'player_death';
                my $values = $event->values;
                say $event->demo_tick, ": user $values->{attacker} killed user $values->{userid} with $values->{weapon}";
        }
}

my $demo = Games::TF2::Demo->new( file => 'match.dem', entities => 0 );
say 'map ', $demo->header->map_name;
$demo->run( My::Kills->new );

# The same with an iterator of items:
my $items = Games::TF2::Demo->new( file => 'match.dem', entities => 0 )->items( kinds => ['GameEvent'] );
while ( defined( my $event = $items->next ) ) {
        say $event->demo_tick, ': ', $event->values->{weapon} if $event->name eq 'player_death';
}

# The match summary and the game state:
my $match = Games::TF2::Demo->new( file => 'match.dem', summary => 1 );
my $state = $match->game_state_at(20000);
say $_->name, ' ', $_->player_class_name, ' ', $_->health foreach grep { $_->team >= 2 } $state->players;
$match->run( My::Kills->new );
say scalar $match->summary->deaths, ' deaths';
```

# DESCRIPTION

Games::TF2::Demo reads the demos (`.dem`) Team Fortress 2 records: the
header, game events, user messages and chat, entities and their changes,
temp entities, sounds, string tables, net messages, console commands,
the players, the game state at any moment and the match summary. It is a
binding of the C API of libtfdemo, the C++17 library of
[tf-demo-parser-cpp](https://github.com/davenonymous/tf-demo-parser-cpp),
which it compiles in: no libtfdemo needs to be installed.

A demo is read frame by frame. For everything a frame tells,
Games::TF2::Demo calls a method of a handler, an object of your class
that composes [Games::TF2::Demo::Handler](https://metacpan.org/pod/Games%3A%3ATF2%3A%3ADemo%3A%3AHandler), with an item: a
[Games::TF2::Demo::Item::GameEvent](https://metacpan.org/pod/Games%3A%3ATF2%3A%3ADemo%3A%3AItem%3A%3AGameEvent) for a game event, a
[Games::TF2::Demo::Item::EntityChange](https://metacpan.org/pod/Games%3A%3ATF2%3A%3ADemo%3A%3AItem%3A%3AEntityChange) for what an update did to an
entity, and so on. Only the methods your class implements are wired, so
what you do not ask for costs nothing. ["items"](#items) gives the same items one
at a time instead.

Items are copies, as is everything the methods below return. They stay
valid after the method returns, after further steps and after the demo is
gone.

A demo that changes the map starts over for the new map, as the game
does: the string tables, game events and entities of the previous map
are dropped, the send tables are kept.

To follow a server live instead of a recorded demo, see
[Games::TF2::Server](https://metacpan.org/pod/Games%3A%3ATF2%3A%3AServer).

# CONSTRUCTOR

## new

```perl
my $demo = Games::TF2::Demo->new( file => $path );
my $demo = Games::TF2::Demo->new( data => $bytes, entities => 0 );
```

Opens a demo from a file, or from a byte string in memory (copied), and
reads its header. Exactly one of `file` and `data` is required. The
decoding options are those of libtfdemo, each true or false:

```
Option         Default  Effect
-------------  -------  -----------------------------------------------
entities       1        decode entities; off, a parse is several times
                        faster, on_entity is never called and there is
                        no game state
temp_entities  1        decode temp entities
sounds         1        decode sounds
summary        0        collect the match summary while reading, see
                        summary
```

Throws a [Games::TF2::Demo::Error](https://metacpan.org/pod/Games%3A%3ATF2%3A%3ADemo%3A%3AError): `IO` for a file that cannot be
read, `Truncated` or `Malformed` for a header that cannot be, and
`Argument` for an unknown option, neither or both of `file` and
`data`, or `data` with characters above 255.

# READING THE DEMO

## step

```perl
my $more = $demo->step($handler);
```

Handles the next frame, calling the methods of `$handler` for what it
tells. Returns 1 while frames follow, 0 once the demo has ended.

## run

```perl
$demo->run($handler);
```

Handles every frame up to the end. Returns the demo.

`step` and `run` throw a [Games::TF2::Demo::Error](https://metacpan.org/pod/Games%3A%3ATF2%3A%3ADemo%3A%3AError) when the demo
cannot be read on (`Truncated` for a demo cut short, `Malformed`, ...);
after that every further step throws `State`. When a handler's method
throws, the rest of the frame is handled without calling the handler,
and `step` or `run` then throws the method's exception as it was
(also when the frame failed as well). The handler must be an object
that does [Games::TF2::Demo::Handler](https://metacpan.org/pod/Games%3A%3ATF2%3A%3ADemo%3A%3AHandler), else `Argument` is thrown.
While an iterator of ["items"](#items) is active, both throw `State`.

## items

```perl
my $items = $demo->items;                                         # every kind
my $items = $demo->items( kinds => [qw(GameEvent EntityChange)] );
while ( defined( my $item = $items->next ) ) { ... }
```

A [Games::TF2::Demo::Iterator](https://metacpan.org/pod/Games%3A%3ATF2%3A%3ADemo%3A%3AIterator) of the items of the kinds asked for, in
the order of the demo. The kinds are the last part of the item class
names: `Tick`, `GameEvent`, `UserMessage`, `EntityChange`,
`TempEntity`, `StringTableChange`, `ConsoleCommand`, `Sound` and
`Message`. Only the callbacks of those kinds are wired. The iterator
steps the demo as it needs items, so it goes on from where ["step"](#step) or
an earlier iterator stopped, and ["step"](#step) after it goes on from where it
stopped.

Only one iterator is active at a time: until `next` has returned undef
or the iterator is gone. While it is active, `step`, `run`,
`game_state_at` and `items` throw `State`. An unknown kind, an empty
list or another option throws `Argument`.

## each\_item

```perl
$demo->each_item( sub ($item) { say ref $item }, kinds => ['Sound'] );
```

Calls the code with each item of ["items"](#items) up to the end of the demo.
Returns the demo. An exception of the code ends the iteration and is
thrown on.

# BETWEEN STEPS

These methods read the demo as it is after the last step (or, from a
handler's method, during the frame being handled).

## header

The demo's [Games::TF2::Demo::Header](https://metacpan.org/pod/Games%3A%3ATF2%3A%3ADemo%3A%3AHeader).

## entity, game\_state, players, player\_by\_entity, player\_by\_user\_id, string\_tables, string\_table, server\_info

The readers of the state, which Games::TF2::Demo shares with
[Games::TF2::Server](https://metacpan.org/pod/Games%3A%3ATF2%3A%3AServer): see [Games::TF2::Demo::StateReader](https://metacpan.org/pod/Games%3A%3ATF2%3A%3ADemo%3A%3AStateReader).

## game\_state\_at

```perl
my $state = $demo->game_state_at($demo_tick);
```

Steps (without a handler) to the first `Packet` frame whose tick is at
or after `$demo_tick`, as `tfdemo gamestate` does, and returns the
["game\_state"](#game_state) there; undef when the demo ends first. A frame already
handled counts not: from a demo past the tick, it steps to the next
`Packet` frame.

## summary

```perl
my $summary = $demo->summary;
```

The match summary so far, a [Games::TF2::Demo::Summary](https://metacpan.org/pod/Games%3A%3ATF2%3A%3ADemo%3A%3ASummary): the users with
their scores, chat lines, deaths, rounds, pauses and direct hits. Needs
the `summary` option, else it throws `State`; the scores and the
direct hits need the `entities` option too.

## diagnostics

The counters of what the demo had that the engine tolerates, so far, as
a [Games::TF2::Demo::Diagnostics](https://metacpan.org/pod/Games%3A%3ATF2%3A%3ADemo%3A%3ADiagnostics).

## last\_frame\_type, last\_frame\_tick

```perl
say $demo->last_frame_type, ' frame at tick ', $demo->last_frame_tick;
```

The type of the frame the last step handled, by its name (`Signon`,
`Packet`, `SyncTick`, `ConsoleCmd`, `UserCmd`, `DataTables`,
`Stop` or `StringTables`), and its tick as the demo has it; undef and
0 before the first step. Unlike the demo tick of the items, the tick of
the signon frames is the server's at the start of the recording. A step
that finds no further frame leaves both at the last frame.

The methods that take a number (`entity`, `game_state_at`,
`player_by_entity`, `player_by_user_id`) throw `Argument` for one
that is no non-negative integer.

# PROPERTIES

The properties of entities and temp entities are those of their server
class, flattened as the engine does. Each has a key `table.prop`: the
name of its send table, a dot and its name, such as
`DT_BasePlayer.m_iHealth` or `DT_TFNonLocalPlayerExclusive.m_vecOrigin[2]`
(the brackets are part of the engine's name). Some keys repeat within a
class, such as the fifteen animation layers of `DT_Animationlayer` or
the match and round values of `DT_TFPlayerScoringDataExclusive`: the
first property keeps the key, the later ones get `#2`, `#3` and so on
in the order of the class's properties
(`DT_TFPlayerScoringDataExclusive.m_iCaptures#2`).

```
Type of the property   Perl value
---------------------  ------------------------------------------------
integer                a number
float                  a number (the float the demo sent)
string                 a character string
vector                 a Games::TF2::Demo::Vector
vector of x and y      a Games::TF2::Demo::Vector with z 0
array                  an array reference of its elements' values
```

A property the server never sent is left out.

# NUMBERS AND NAMES

Teams, player classes, building kinds and projectile kinds are the
numbers of the C API; a `*_name` method next to each gives the name the
`tfdemo` tool prints (`team` and `team_name`, `player_class` and
`player_class_name`, `kind` and `kind_name`). See
[Games::TF2::Demo::Names](https://metacpan.org/pod/Games%3A%3ATF2%3A%3ADemo%3A%3ANames). Flags of the C API (`is_bot`, `alive`,
`critical`, ...) are 1 or 0.

# STRINGS

Every string from a demo (names, event values, string properties,
string table texts, chat, console commands, the header) is decoded from
UTF-8 to a Perl character string. A byte that starts no well-formed
UTF-8 sequence becomes U+FFFD, one per byte, as in the JSON of the
`tfdemo` tool. The data of user messages and the user data of string
tables stay bytes.

# THREADS

A demo belongs to the thread that opened it: a new ithread does not get
a copy (`CLONE_SKIP`). Demos in separate threads share nothing.

# SEE ALSO

[Games::TF2::Demo::Handler](https://metacpan.org/pod/Games%3A%3ATF2%3A%3ADemo%3A%3AHandler), [Games::TF2::Demo::Iterator](https://metacpan.org/pod/Games%3A%3ATF2%3A%3ADemo%3A%3AIterator),
[Games::TF2::Demo::Error](https://metacpan.org/pod/Games%3A%3ATF2%3A%3ADemo%3A%3AError), [Games::TF2::Server](https://metacpan.org/pod/Games%3A%3ATF2%3A%3AServer) for live connections,
the guide `docs/guide.md` of
[perl-tfdemo](https://github.com/davenonymous/perl-tfdemo), and
[tf-demo-parser-cpp](https://github.com/davenonymous/tf-demo-parser-cpp)
with its C API documentation.

# AUTHOR

davenonymous <perl@davenonymous.com>

# COPYRIGHT AND LICENSE

Copyright 2026 davenonymous

This library is free software; you can redistribute it and/or modify it under
the same terms as Perl itself.

libtfdemo, which this distribution contains in `libtfdemo/`, is
Copyright 2026 davenonymous under the MIT license, see
`libtfdemo/LICENSE.txt`; it is a port of tf-demo-parser, whose license
is `libtfdemo/licenses/tf-demo-parser.txt`.
