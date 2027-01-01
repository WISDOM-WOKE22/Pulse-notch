#!/usr/bin/perl
# Loads PulseNotch's Now Playing library inside Apple's own perl (MUSIC.md §3.1). Since macOS 15.4
# only Apple-signed processes may read what the system is playing.
#   now-playing.pl <library> stream | test | send <command id> | seek <microseconds>
use strict;
use warnings;
use DynaLoader;

my $path = shift @ARGV or die "usage: now-playing.pl <library> <mode>\n";
my $lib = DynaLoader::dl_load_file($path, 0) or die DynaLoader::dl_error() . "\n";
my $sym = DynaLoader::dl_find_symbol($lib, "pn_now_playing_main") or die "missing entry point\n";
DynaLoader::dl_install_xsub("main::pn_now_playing_main", $sym);
&main::pn_now_playing_main();
