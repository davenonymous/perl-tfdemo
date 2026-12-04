# Games::TF2::Demo: reading TF2 demos from Perl

`Games::TF2::Demo` reads Team Fortress 2 demos (`.dem`) in Perl, and `Games::TF2::Server` follows a running
server live. Both are XS bindings of the C API of libtfdemo, the C++17 library of
[tf-demo-parser-cpp](https://github.com/davenonymous/tf-demo-parser-cpp), and compile libtfdemo in, so no
libtfdemo has to be installed. This page is a guide; the POD of each module is the reference
(`perldoc Games::TF2::Demo`, `perldoc Games::TF2::Server`).

Every demo example below ran against `process-6v6.dem`, the anonymized match of libtfdemo's test data, the live
examples against a test server on `sv_lan 1` with a bot match on `cp_badlands`; each shows its real output.

## Contents

- [Installing from a checkout](#installing-from-a-checkout)
- [Opening a demo](#opening-a-demo)
- [Handlers](#handlers)
- [Stepping and entities](#stepping-and-entities)
- [Iterating over items](#iterating-over-items)
- [The match summary](#the-match-summary)
- [The game state](#the-game-state)
- [Players, string tables and the server info](#players-string-tables-and-the-server-info)
- [Errors](#errors)
- [Live connections](#live-connections)
- [RCON](#rcon)

## Installing from a checkout

The binding needs Perl 5.26 or later, a C and a C++17 compiler, `ExtUtils::CppGuess` and the modules of
`cpanfile` (Object::Pad, Exception::Class, Readonly). In a checkout, `perl Makefile.PL` fetches the libtfdemo
release that `libtfdemo.lock` pins (with `tools/fetch-libtfdemo.sh`, which needs `sh` and `curl`) and copies its
sources into `libtfdemo/`:

```sh
cpanm --installdeps .
perl Makefile.PL
make
TFDEMO_TEST_DEMOS=/path/to/test-data/demos make test
make install
```

`TFDEMO_TEST_DEMOS` names the directory with `process-6v6.dem`; without it most tests skip. The tarball that
`make dist` builds carries `libtfdemo/`, so installing from it needs no network.

## Opening a demo

`new` opens a file (`file => $path`) or bytes in memory (`data => $bytes`) and reads the header. The
decoding options are those of libtfdemo: `entities`, `temp_entities` and `sounds` default to 1, `summary` to 0.
Turning `entities` off makes a parse several times faster when you need no entities.

```perl
use v5.26;
use Games::TF2::Demo;

my $demo   = Games::TF2::Demo->new( file => 'process-6v6.dem', entities => 0 );
my $header = $demo->header;
printf "%s on %s, %.0f seconds, %d ticks\n", $header->client_name, $header->map_name, $header->playback_time, $header->playback_ticks;
```

```
SourceTV Demo on cp_process_f12, 1821 seconds, 121403 ticks
```

## Handlers

A handler is an object of a class that composes the role `Games::TF2::Demo::Handler` and has some of the
methods `on_tick`, `on_game_event`, `on_user_message`, `on_entity`, `on_temp_entity`,
`on_string_table_changed`, `on_console_command`, `on_sound` and `on_message`. Each gets an item object, such
as a `Games::TF2::Demo::Item::GameEvent`. Only the methods your class has are wired into libtfdemo, so the
rest cost nothing. `run` reads the demo to its end:

```perl
use v5.26;
use Object::Pad;
use Games::TF2::Demo;

class Kills :does(Games::TF2::Demo::Handler) {
	field %by_weapon :reader;

	method on_game_event ($event) {
		return unless $event->name eq 'player_death';
		++$by_weapon{ $event->values->{weapon} };
	}
}

my $kills = Kills->new;
Games::TF2::Demo->new( file => 'process-6v6.dem', entities => 0 )->run($kills);
my %by_weapon = $kills->by_weapon;
printf "%4d  %s\n", $by_weapon{$_}, $_ foreach ( sort { $by_weapon{$b} <=> $by_weapon{$a} } keys %by_weapon )[ 0 .. 4 ];
```

```
  89  scattergun
  38  quake_rl
  26  tf_projectile_rocket
  24  tf_projectile_pipe_remote
  11  tf_projectile_pipe
```

Items are copies: keep them as long as you like. When a method throws, the rest of its frame is handled
without calling the handler again, and `step` or `run` throws the method's exception as it was.

## Stepping and entities

`step` handles one frame and returns false once the demo has ended. Between steps you can read the demo:
`entity`, `game_state`, `players`, `string_table`, `server_info`, `last_frame_type` and `last_frame_tick`.
Entity properties are keyed `table.prop`; a key that repeats within a class gets `#2`, `#3` for its later
properties. A vector is a `Games::TF2::Demo::Vector`, an array an array reference.

```perl
use v5.26;
use Object::Pad;
use Games::TF2::Demo;

class Quiet :does(Games::TF2::Demo::Handler) { }

my $demo  = Games::TF2::Demo->new( file => 'process-6v6.dem' );
my $quiet = Quiet->new;
while ( $demo->step($quiet) ) {
	last if $demo->last_frame_type eq 'Packet' && $demo->last_frame_tick >= 20000;
}
my $player = $demo->entity(4);
# Players send x and y as a vector of two and z apart.
my ( $x, $y ) = $player->prop('DT_TFNonLocalPlayerExclusive.m_vecOrigin')->to_array;
my $z = $player->prop('DT_TFNonLocalPlayerExclusive.m_vecOrigin[2]');
say $player->class_name, ' with ', $player->prop('DT_BasePlayer.m_iHealth'), " health at ($x, $y, $z)";
```

```
CTFPlayer with 38 health at (-495.875, 96.75, 639.625)
```

An entity change (`on_entity`) carries only the properties the update sent; `entity` reads the whole entity.

## Iterating over items

`items` returns an iterator over the same items a handler gets, of the kinds you ask for (the last part of the
item class name: `Tick`, `GameEvent`, `UserMessage`, `EntityChange`, `TempEntity`, `StringTableChange`,
`ConsoleCommand`, `Sound`, `Message`). Only those kinds are wired. The iterator steps the demo as it needs
items, so it shares the position with `step` and `run`. This prints what players said in chat up to a tick:

```perl
use v5.26;
use Games::TF2::Demo;

my $demo  = Games::TF2::Demo->new( file => 'process-6v6.dem', entities => 0 );
my $items = $demo->items( kinds => ['UserMessage'] );
while ( defined( my $message = $items->next ) ) {
	my $chat = $message->chat or next;
	next unless $chat->kind =~ /\ATF_Chat_/;
	say $message->demo_tick, ' ', $chat->from, ': ', $chat->text;
	last if $message->demo_tick > 60000;
}
undef $items;    # no longer active: step, run and items work again
say 'stopped at tick ', $demo->last_frame_tick;
```

```
6362 RED 4: hgQAZHWH
7179 RED 4: :C
15021 RED 4: USS
15076 RED 4: USS
15951 RED 6: ooss
16495 RED 4: osu
16577 RED 4: !
56197 RED 4: ;:CCC
67599 RED 4: ns tho
stopped at tick 67599
```

Only one iterator is active at a time: until its `next` has returned undef, or until it is gone. Meanwhile
`step`, `run`, `game_state_at` and another `items` throw `Games::TF2::Demo::Error::State`.
`each_item(sub { ... }, kinds => [...])` calls a function with every item instead.

## The match summary

With `summary => 1`, libtfdemo collects the match summary while reading: users with their scores and the
classes they spawned as, chat lines, deaths, rounds, pauses and direct hits. `summary` returns it at any point,
as far as the demo has been read. The scores and direct hits need entities.

```perl
use v5.26;
use Object::Pad;
use Games::TF2::Demo;

class Quiet :does(Games::TF2::Demo::Handler) { }

my $demo = Games::TF2::Demo->new( file => 'process-6v6.dem', summary => 1 );
$demo->run( Quiet->new );
my $summary = $demo->summary;
foreach my $user ( grep { !$_->is_bot } $summary->users ) {
	printf "%-6s %-4s %-8s %3d kills %3d deaths %6d damage\n", $user->name, $user->team_name, join( ',', sort keys $user->classes->%* ), $user->scores->{kills}, $user->scores->{deaths},
		$user->scores->{damage};
}
printf "round %d: %s won after %.0f seconds\n", $_ + 1, ( $summary->rounds )[$_]->winner_name, ( $summary->rounds )[$_]->length foreach 0 .. 1;
```

```
RED 1  red  soldier   14 kills  23 deaths   8409 damage
RED 2  red  scout,sniper  22 kills  14 deaths   7387 damage
BLU 1  blue demoman   25 kills  18 deaths   8236 damage
RED 3  red  engineer,soldier  23 kills  22 deaths   7641 damage
BLU 2  blue engineer,scout,sniper  32 kills  12 deaths   9152 damage
BLU 3  blue soldier   16 kills  22 deaths   8087 damage
RED 4  red  engineer,heavy,scout,sniper  30 kills  17 deaths   9612 damage
BLU 4  blue engineer,heavy,scout,sniper,spy  17 kills  18 deaths   7636 damage
RED 5  red  medic      1 kills  12 deaths    450 damage
BLU 5  blue engineer,medic,soldier   0 kills  14 deaths    310 damage
RED 6  red  demoman   19 kills  16 deaths   8639 damage
BLU 6  blue soldier   14 kills  25 deaths   6191 damage
round 1: red won after 217 seconds
round 2: red won after 459 seconds
```

Teams, classes and kinds are numbers, each with a `*_name` method that gives the name the `tfdemo` tool prints
(`team_name`, `player_class_name`, `kind_name`).

## The game state

`game_state` returns the players, buildings, projectiles, control points and payload carts as they are now.
`game_state_at($tick)` steps to the first packet frame at or after a demo tick, as `tfdemo gamestate` does, and
returns the state there, or undef when the demo ends first.

```perl
use v5.26;
use Games::TF2::Demo;

my $demo  = Games::TF2::Demo->new( file => 'process-6v6.dem' );
my $state = $demo->game_state_at(20000) or die "the demo ends before tick 20000\n";
foreach my $player ( grep { $_->team >= 2 } $state->players ) {
	printf "%-6s %-4s %-8s %3d health at %s\n", $player->name, $player->team_name, $player->player_class_name, $player->health, $player->origin;
}
say $_->kind_name, ' of entity ', $_->owner foreach $state->projectiles;
```

```
RED 1  red  soldier  200 health at (-1729.375, -2191.875, 775.125)
RED 2  red  scout     56 health at (-254.625, -73.125, 645.875)
BLU 1  blue demoman   38 health at (-495.875, 96.75, 639.625)
RED 3  red  soldier  184 health at (-1667, -1360.625, 767)
BLU 2  blue scout    176 health at (-3038.875, -1738.25, 540.5)
BLU 3  blue soldier  295 health at (-3063.125, -1880.5, 644.5)
RED 4  red  scout    137 health at (-1822.375, -2248.75, 768)
BLU 4  blue spy      125 health at (-4608, -1120, 576)
RED 5  red  medic    150 health at (-1711.75, -2222.375, 775.125)
BLU 5  blue medic    128 health at (-3511, -2156, 576)
RED 6  red  demoman  260 health at (-1901.25, -2140.625, 768)
BLU 6  blue soldier  206 health at (-3336.625, -2216, 576)
rocket of entity 13
sticky of entity 4
```

## Players, string tables and the server info

`players` lists the players of the `userinfo` table; `player_by_user_id` and `player_by_entity` look one up
(game events name players by user id). `string_tables` lists the table names, `string_table($name)` copies a
table. `server_info` is undef until the demo's server info has come.

```perl
use v5.26;
use Games::TF2::Demo;

my $demo = Games::TF2::Demo->new( file => 'process-6v6.dem', entities => 0 );
$demo->each_item( sub ($item) { }, kinds => ['Tick'] );
say join ', ', map { $_->user_id . ' ' . $_->name } ( $demo->players )[ 0 .. 3 ];
say 'user 5 is ', $demo->player_by_user_id(5)->name;
my $models = $demo->string_table('modelprecache');
say $models->size, ' models, the first ', $models->text(1);
my $info = $demo->server_info;
say $info->host_name, ' on ', $info->os, ', ', $info->max_clients, ' clients';
```

```
2 SourceTV, 3 RED 1, 4 RED 2, 5 BLU 1
user 5 is BLU 1
1218 models, the first maps/cp_process_f12.bsp
SourceTV on linux, 25 clients
```

`diagnostics` counts what the demo had that the engine tolerates, such as dropped sound messages.

## Errors

Every failure of the library is a `Games::TF2::Demo::Error` (an Exception::Class object) of a subclass per
status of the C API: `IO`, `Truncated`, `Malformed`, `Unsupported`, `State`, `Argument`, `Internal` and, of
live connections, `Network`, `Timeout` and `Rejected`. `kind`
is the lower case class name, `message` the library's message. Mistakes the binding finds itself, such as an
unknown option, are `Argument`. A demo cut in the middle of a frame:

```perl
use v5.26;
use Feature::Compat::Try;
use Object::Pad;
use Games::TF2::Demo;

class Quiet :does(Games::TF2::Demo::Handler) { }

# Core try/catch (behind Feature::Compat::Try from perl 5.34 on) warns as
# experimental before perl 5.40.
no if $] >= 5.034, warnings => qw(experimental::try);

open my $file, '<:raw', 'process-6v6.dem' or die $!;
read $file, my $start, 2_000_000;
try {
	Games::TF2::Demo->new( data => $start )->run( Quiet->new );
}
catch ($error) {
	die $error unless ref $error && $error->isa('Games::TF2::Demo::Error');
	say $error->kind, ': ', $error->message;
}
```

```
truncated: frame of 749 bytes with 43 left in the file
```

After a failed step every further step throws `State`.

## Live connections

`Games::TF2::Server` connects to a running server with libtfnet and builds the same state a demo does. There
are two kinds of connection, each its own class:

- `Games::TF2::Server::SourceTV`: a spectator on the server's SourceTV port (`tv_port`), on any server with
  SourceTV.
- `Games::TF2::Server::Player`: a player on the game port of a server on `sv_lan 1`. libtfnet's LAN guard refuses
  any address that resolves to no private address, before anything is sent.

Both need `tables`, a demo the same server build recorded (`tv_record`), for the server's send tables. A
connection reports nothing until it is subscribed to something, and does nothing between calls: `poll` and
`run` receive, answer the server and send. `run` hands the events to a handler, an object of a class that
composes `Games::TF2::Server::Handler`, until the connection ends. The state readers of a demo (`entity`,
`game_state`, `players`, `server_info`, ...) read the connection's state as it is after the last poll.

Watching the control points through SourceTV:

```perl
use v5.26;
use Object::Pad;
use Games::TF2::Server::SourceTV;

class Watcher :does(Games::TF2::Server::Handler) {
	field $server :param;
	field $frames = 0;

	method on_server_info ($event) {
		say 'map ', $event->server_info->map_name;
	}

	method on_entity_frame ($frame) {
		return unless ++$frames == 100;
		my ($objectives) = $frame->entities;
		say 'control points: ', $objectives->props->{m_iNumControlPoints};
		my $first = $objectives->props->{m_vCPPositions}[0];
		say 'first at ', join ' ', map { sprintf '%.0f', $_ } $first->x, $first->y, $first->z;
		say scalar( $server->players ), ' players in the state';
		$server->disconnect('seen enough');
	}

	method on_disconnected ($event) {
		say 'disconnected (', $event->cause, '): ', $event->reason;
	}
}

my $server = Games::TF2::Server::SourceTV->new(
	address => '172.24.140.73:27020',
	tables  => 'smoke.dem',
);
$server->subscribe( entity_class => 'CTFObjectiveResource', prop => 'm_iNumControlPoints', prop => 'm_vCPPositions' );
$server->run( Watcher->new( server => $server ) );
```

```
map cp_badlands
control points: 5
first at -768 -4096 -4
13 players in the state
disconnected (local): seen enough
```

`m_vCPPositions` is an array property. libtfnet's C API does not hand out the elements of an array in an entity
frame, so they are read from the entity of the connection's state, as it is after the poll.

A player polls by itself here, joins a team once the signon is complete and walks north with `set_controls`:

```perl
use v5.26;
use Games::TF2::Server::Player;

my $player = Games::TF2::Server::Player->new(
	address => '172.24.140.73:27015',
	tables  => 'smoke.dem',
	name    => 'tester',
);
$player->subscribe( 'self', prop => 'm_iHealth', prop => 'm_iClass' );

my $frames = 0;
while ( $player->phase ne 'disconnected' ) {
	foreach my $event ( $player->poll(100) ) {
		if ( $event->isa('Games::TF2::Server::Event::InGame') ) {
			$player->send_command('jointeam blue');
			$player->send_command('joinclass soldier');
			$player->set_controls( buttons => 8, view_angles => [ 0, 90, 0 ] );    # walk north
		}
		next unless $event->isa('Games::TF2::Server::Event::EntityFrame');
		next unless ++$frames == 300;
		my ($me) = $event->entities;
		say "entity ", $me->index, ': class ', $me->props->{m_iClass}, ', health ', $me->props->{m_iHealth};
		$player->disconnect('done');
	}
}
```

```
entity 14: class 3, health 200
```

`subscribe` takes a list: `entity => $index`, `entity_class => $name`, `self` (a player's own entity),
`prop => $name`, `events` or `event => $name`, `user_messages`, `chat`, `menus`, `convars`, `prints`,
`cvar_queries` and `stats => $milliseconds`; `unsubscribe` takes the same. How a player answers the server's cvar
queries is set with `cvar_answers` and `set_cvar_answer` (see the POD of `Games::TF2::Server`).

A failed connect throws: `Rejected` with the server's reason or the LAN guard's, `Timeout` without an answer,
`Network` when the address does not resolve:

```perl
use v5.26;
use Feature::Compat::Try;
use Games::TF2::Server::Player;

no if $] >= 5.034, warnings => qw(experimental::try);

try {
	Games::TF2::Server::Player->new( address => '8.8.8.8:27015', tables => 'process-6v6.dem' );
}
catch ($error) {
	say $error->kind, ': ', $error->message;
}
```

```
rejected: 8.8.8.8:27015 is no private address (loopback, RFC 1918, link-local, CGNAT, IPv6 unique local or link-local): tfnet players only join servers on sv_lan 1
```

## RCON

`Games::TF2::Server::Rcon` runs console commands on a server over the Source RCON protocol: the tool for tests
and scripts that set a server up, check its state and watch its log. It is plain Perl and blocking, and loads no
XS. `new` connects and logs in at once; `wait_for_server` retries for a while, for a server that is still
starting. `run` returns a command's whole output, also when it spans several packets, and when the server
closed the idle connection (a restart) the next `run` connects again. `cvar` and `set_cvars` read and set
cvars, `status` parses the console command `status`, and `listen_log` receives the server's log over UDP
(`logaddress_add`); a listener registers again after a reconnect and removes its address when it goes away.

Against the test server, with two bots added:

```perl
use v5.26;
use Games::TF2::Server::Rcon;

my $rcon = Games::TF2::Server::Rcon->wait_for_server(
	port     => 27515,
	password => 'tf2dev',
	seconds  => 120,
);
say $rcon->run('sm version') =~ /(SourceMod Version: .*)/;

my %before = $rcon->set_cvars( mp_timelimit => 30 );
say 'mp_timelimit was ', $before{mp_timelimit}, ', is ', $rcon->cvar('mp_timelimit');
$rcon->set_cvars(%before);

$rcon->run('tf_bot_add 2');
my $status = $rcon->status;
say $status->map, ', ', scalar( $status->players ), ' of ', $status->max_players, ' players';
say ' ', $_->user_id, ' ', $_->name, ( $_->bot ? ' (bot)' : '' ) foreach $status->players;

my $log = $rcon->listen_log;
$rcon->run('say hello');
while ( my $line = $log->next_line(5) ) {
	next unless $line->text =~ /say "hello"/;
	say $line->time, ' ', $line->text;
	last;
}
$log->close;
$rcon->run('tf_bot_kick all');
```

```
SourceMod Version: 1.12.0.7263
mp_timelimit was 0, is 30
cp_badlands, 2 of 25 players
 6 MindlessElectrons (bot)
 7 TAAAAANK! (bot)
15:51:56 "Console<0><Console><Console>" say "hello"
```

srcds sends no log to a loopback address, so for a server on this machine the listener gives the server the
address this machine uses towards other hosts; a server in a container network may need `address` set to the
address it reaches this machine at. Failures are the errors of the section [Errors](#errors): `Network` and
`Timeout` when the server cannot be reached or stays silent, `Rejected` for a wrong password, `Argument` for
an unknown cvar or a command the server cannot take.
