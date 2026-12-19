use strict;
use warnings;
use utf8;
use open ':std', ':encoding(UTF-8)';

$| = 1; 

sub trim {
    my ($s) = @_;
    $s =~ s/^\x{FEFF}//;
    $s =~ s/^\s+//;
    $s =~ s/\s+\z//;
    return $s;
}

sub load_dictionary {
    my ($path) = @_;
    my %known;

    open(my $fh, '<:encoding(UTF-8)', $path)
        or die "Не удалось открыть словарь '$path': $!\n";

    while (my $line = <$fh>) {
        $line = trim($line);
        next if $line eq '' || $line =~ /^#/;
        $known{ lc($line) } = 1;
    }
    close($fh);

    return \%known;
}

sub read_text_source {
    my ($path) = @_;

    if (defined $path && $path ne '') {
        open(my $fh, '<:encoding(UTF-8)', $path)
            or die "Не удалось открыть текст '$path': $!\n";
        local $/;
        my $content = <$fh>;
        close($fh);
        $content =~ s/^\x{FEFF}//;
        return $content;
    }

    print "Введите текст (для завершения оставьте пустую строку):\n";
    my $content = '';
    while (my $line = <STDIN>) {
        $line =~ s/\r?\n\z//;
        last if $line eq '';
        $content .= "$line\n";
    }
    return $content;
}

sub append_to_dictionary {
    my ($path, $words_ref) = @_;

    # Если файл не пуст и не заканчивается переводом строки - добавим его
    my $need_newline = 0;
    if (-s $path) {
        open(my $rfh, '<:raw', $path)
            or die "Не удалось проверить конец файла '$path': $!\n";
        seek($rfh, -1, 2);
        read($rfh, my $last_byte, 1);
        close($rfh);
        $need_newline = ($last_byte ne "\n");
    }

    open(my $fh, '>>:encoding(UTF-8)', $path)
        or die "Не удалось дописать в словарь '$path': $!\n";
    print $fh "\n" if $need_newline;
    for my $w (@$words_ref) {
        print $fh "$w\n";
    }
    close($fh);
}

# Точка входа 
my $dict_path = shift @ARGV;
if (!defined $dict_path || $dict_path eq '') {
    print "Путь к словарю [known_words.txt]: ";
    my $input = <STDIN>;
    $dict_path = defined $input ? trim($input) : '';
    $dict_path = 'known_words.txt' if $dict_path eq '';
}

my $text_path = shift @ARGV;
if (!defined $text_path && -t STDIN) {
    print "Путь к текстовому файлу (Enter - ввести текст вручную): ";
    my $input = <STDIN>;
    $text_path = defined $input ? trim($input) : '';
}

my $known_ref = load_dictionary($dict_path);
my $text      = read_text_source($text_path);

my $total_words = 0;
my %all_unique;
my %unknown_freq;

# Выделяем слова из любых букв (латиница, диакритика, кириллица), включая слова через дефис
while ($text =~ /([\p{L}]+(?:-[\p{L}]+)*)/g) {
    my $word = lc($1);
    $total_words++;
    $all_unique{$word} = 1;
    if (!exists $known_ref->{$word}) {
        $unknown_freq{$word}++;
    }
}

my @sorted_unknown = sort {
    $unknown_freq{$b} <=> $unknown_freq{$a}
        || $a cmp $b
} keys %unknown_freq;

print "\n=== Статистика текста ===\n";
print "Словарь:          $dict_path (слов: " . scalar(keys %$known_ref) . ")\n";
print "Всего слов:       $total_words\n";
print "Уникальных слов:  " . scalar(keys %all_unique) . "\n";
print "Незнакомых слов:  " . scalar(@sorted_unknown) . "\n\n";

if (!@sorted_unknown) {
    print "Все слова из текста уже есть в словаре!\n";
    exit 0;
}

printf "%-20s %s\n", "Слово", "Встретилось";
print "-" x 33 . "\n";
for my $w (@sorted_unknown) {
    printf "%-20s %d\n", $w, $unknown_freq{$w};
}

print "\nДобавить слова в словарь? (через пробел, 'all' или Enter для пропуска): ";
my $answer = <STDIN>;
$answer = defined $answer ? trim($answer) : '';

if ($answer ne '') {
    my @to_add;
    if (lc($answer) eq 'all') {
        @to_add = @sorted_unknown;
    } else {
        my %picked;
        for my $tok (split /\s+/, lc($answer)) {
            if (exists $unknown_freq{$tok} && !$picked{$tok}) {
                push @to_add, $tok;
                $picked{$tok} = 1;
            }
        }
    }

    if (@to_add) {
        append_to_dictionary($dict_path, \@to_add);
        print "Добавлено в '$dict_path': " . join(', ', @to_add) . "\n";
    } else {
        print "Совпадений со списком незнакомых слов не найдено.\n";
    }
}
