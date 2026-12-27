#!/usr/bin/perl
use strict;
use warnings;
use IO::Socket::INET;
use JSON::PP qw(decode_json encode_json);
use File::Basename qw(dirname);
use Cwd qw(abs_path);

my $DIR         = dirname(abs_path($0));
my $HTML_PATH   = "$DIR/index.html";
my $CONFIG_PATH = $ENV{GRANDMA_CONFIG} || "$DIR/config.json";
my $DRY         = $ENV{GRANDMA_DRY_RUN} ? 1 : 0;
my $HOST        = '127.0.0.1';

sub read_file_raw {
    my ($path) = @_;
    open my $fh, '<:raw', $path or return undef;
    local $/;
    my $data = <$fh>;
    close $fh;
    return $data;
}

sub load_config {
    my $raw = read_file_raw($CONFIG_PATH);
    return undef unless defined $raw;
    my $cfg = eval { decode_json($raw) };
    return undef if $@ || ref($cfg) ne 'HASH';
    return ($cfg, $raw);
}

sub build_allowlist {
    my ($cfg) = @_;
    my %allowed;
    my $apps = $cfg->{apps};
    return %allowed unless ref($apps) eq 'ARRAY';

    for my $app (@$apps) {
        next unless ref($app) eq 'HASH';
        my $id     = $app->{id};
        my $kind   = $app->{kind};
        my $target = $app->{target};
        next unless defined $id && $id =~ /\A[a-z0-9_-]+\z/;
        next unless defined $kind && ($kind eq 'mac_app' || $kind eq 'web_app');
        next unless defined $target && length($target) > 0;
        $allowed{$id} = {
            id     => $id,
            kind   => $kind,
            target => $target,
        };
    }
    return %allowed;
}

sub launch_app {
    my ($entry) = @_;
    return 1 if $DRY;

    my $kind   = $entry->{kind};
    my $target = $entry->{target};

    if ($kind eq 'web_app') {
        return 0 unless $target =~ m{\Ahttps?://\S+\z}i;
        if (-d '/Applications/Google Chrome.app') {
            system('/usr/bin/open', '-na', 'Google Chrome', '--args', "--app=$target");
        } else {
            system('/usr/bin/open', '-a', 'Safari', $target);
        }
        return 1;
    }

    if ($kind eq 'mac_app') {
        return 0 if $target =~ /[\x00-\x1f]/;
        system('/usr/bin/open', '-a', $target);
        return 1;
    }

    return 0;
}

sub send_resp {
    my ($cli, $code, $status, $ctype, $body) = @_;
    $body = '' unless defined $body;
    my $len = length($body);
    print $cli "HTTP/1.1 $code $status\r\n"
             . "Content-Type: $ctype\r\n"
             . "Content-Length: $len\r\n"
             . "Cache-Control: no-store\r\n"
             . "X-Content-Type-Options: nosniff\r\n"
             . "Connection: close\r\n\r\n"
             . $body;
}

my ($boot_cfg) = load_config();
die "Cannot read valid JSON from $CONFIG_PATH\n" unless $boot_cfg;

my $PORT = $ENV{GRANDMA_PORT} || $boot_cfg->{port} || 41990;
die "Invalid port: $PORT\n" unless $PORT =~ /\A\d+\z/ && $PORT >= 1 && $PORT <= 65535;

my $srv = IO::Socket::INET->new(
    LocalAddr => $HOST,
    LocalPort => $PORT,
    Proto     => 'tcp',
    Listen    => 16,
    ReuseAddr => 1,
) or die "Cannot bind $HOST:$PORT: $!\n";

$SIG{CHLD} = 'IGNORE';
$SIG{PIPE} = 'IGNORE';

while (my $cli = $srv->accept()) {
    my $req = <$cli>;
    if (!defined $req) {
        close $cli;
        next;
    }

    my ($method, $path) = $req =~ /\A([A-Z]+)\s+(\S+)/;
    $method ||= 'GET';
    $path   ||= '/';
    $path =~ s/\?.*\z//;

    # Drain incoming request headers
    while (my $hdr = <$cli>) {
        last if $hdr =~ /\A\r?\n\z/;
    }

    if ($method eq 'GET' && ($path eq '/' || $path eq '/index.html')) {
        my $body = read_file_raw($HTML_PATH);
        if (defined $body) {
            send_resp($cli, 200, 'OK', 'text/html; charset=utf-8', $body);
        } else {
            send_resp($cli, 500, 'Internal Server Error', 'text/plain; charset=utf-8', 'index.html missing');
        }
    } elsif ($method eq 'GET' && $path eq '/api/health') {
        send_resp($cli, 200, 'OK', 'application/json; charset=utf-8', encode_json({ ok => JSON::PP::true }));
    } elsif ($method eq 'GET' && $path eq '/api/config') {
        my ($cfg, $raw) = load_config();
        if (defined $cfg) {
            send_resp($cli, 200, 'OK', 'application/json; charset=utf-8', $raw);
        } else {
            send_resp($cli, 500, 'Internal Server Error', 'application/json; charset=utf-8',
                encode_json({ ok => JSON::PP::false, error => 'invalid config.json' }));
        }
    } elsif ($method eq 'GET' && $path =~ m{\A/icons/([a-z0-9_-]+\.png)\z}) {
        my $icon_data = read_file_raw("$DIR/icons/$1");
        if (defined $icon_data) {
            send_resp($cli, 200, 'OK', 'image/png', $icon_data);
        } else {
            send_resp($cli, 404, 'Not Found', 'text/plain; charset=utf-8', 'Icon not found');
        }
    } elsif ($method eq 'POST' && $path =~ m{\A/api/open/([a-z0-9_-]+)\z}) {
        my $id = $1;
        my ($cfg) = load_config();
        if (!defined $cfg) {
            send_resp($cli, 500, 'Internal Server Error', 'application/json; charset=utf-8',
                encode_json({ ok => JSON::PP::false, error => 'config unavailable' }));
        } else {
            my %allowed = build_allowlist($cfg);
            if (exists $allowed{$id}) {
                my $launched = launch_app($allowed{$id});
                if ($launched) {
                    my %resp = (ok => JSON::PP::true, app => $id);
                    $resp{dry_run} = JSON::PP::true if $DRY;
                    send_resp($cli, 200, 'OK', 'application/json; charset=utf-8', encode_json(\%resp));
                } else {
                    send_resp($cli, 400, 'Bad Request', 'application/json; charset=utf-8',
                        encode_json({ ok => JSON::PP::false, error => 'invalid app target' }));
                }
            } else {
                send_resp($cli, 400, 'Bad Request', 'application/json; charset=utf-8',
                    encode_json({ ok => JSON::PP::false, error => 'app not allowed' }));
            }
        }
    } else {
        send_resp($cli, 404, 'Not Found', 'text/plain; charset=utf-8', 'Not found');
    }

    close $cli;
}
