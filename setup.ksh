#!/usr/bin/env ksh
#-------------------------------------------------------------------------------
#         Copyright (C) 2023    Steve Price    SuperStevePrice@gmail.com
#
#                       GNU GENERAL PUBLIC LICENSE
#                        Version 3, 29 June 2007
#-------------------------------------------------------------------------------

#-------------------------------------------------------------------------------
# PROGRAM:
#   setup.ksh
#
# PURPOSE:
#   Configures files and installs them with correct permissons. Creates symbolic
#   links for *sh files in ~/bin.
#
# USAGE:
#   Run "ksh setup.ksh" to invoke this script, which invokes prep.ksh and logs all.
#   Run "ksh setup.ksh -d" to enable debug mode.
#
#-------------------------------------------------------------------------------
# Manifest:
#   See contents of folders dots and prep under this project's root folder.
#-------------------------------------------------------------------------------
# Always run from this script's own directory, regardless of where it
# was invoked from. Every relative path below (bin/, docs/, dots/,
# logs/installation_list.log, etc.) assumes the current directory IS
# the repo root -- true when you cd into the repo and run ./setup.ksh,
# but not when it's invoked by a full path from somewhere else (e.g.
# ~/Projects/SS/setup.ksh while sitting in ~/Downloads). In that case
# every relative lookup silently resolves against the WRONG directory,
# the per-file install loop finds nothing to check, and you get a
# clean-looking "nothing required installation" that really means
# "found no files to even look at."
cd "$(dirname "$0")" || { print -u2 "Error: can't cd to $(dirname "$0")"; exit 1; }

typeset -i line_count

platform=$(uname)
case $platform in
    Darwin) x_path=/opt/X11/bin ;;
    *)      x_path=$(dirname $(which xterm)) ;;
esac


log="logs/installation_list.log"

# final lines of each file installed by this script
timestamp="# Last installed: $(printf "%(%Y-%m-%d %H:%M:%S)T")"
line=$(print "#$(printf -- '-%.0s' {1..79})")
EoF=$(print "#-- End of File $(printf -- '-%.0s' {1..64})")
final_lines="${line}\n${timestamp}\n${EoF}"

# full path to cat, cp, and head
cat=$(which cat)
cp=$(which cp)
head=$(which head)

# Directories bin and dots and their filenames
dots=$(ls dots)
dots_dir=dots
dots_home_dir=~

bins=$(ls bin)
bin_dir=bin
bin_home_dir=~/bin

docs=$(ls docs)
docs_dir=docs
docs_home_dir=~/Documents
docs_backup_dir=~/Documents/backup


public_home=~/Public/home
public_bin=~/Public/bin
public_docs=~/Public/docs
bin_backup_dir=~/bin/backup
home_backup_dir=~/backup

mkdir -p $public_home >/dev/null 2>&1
mkdir -p $public_bin >/dev/null 2>&1
mkdir -p $public_docs >/dev/null 2>&1
mkdir -p $bin_backup_dir >/dev/null 2>&1
mkdir -p $home_backup_dir >/dev/null 2>&1
mkdir -p docs >/dev/null 2>&1
mkdir -p templates >/dev/null 2>&1
mkdir -p $docs_dir >/dev/null 2>&1
mkdir -p $docs_home_dir >/dev/null 2>&1
mkdir -p $docs_backup_dir >/dev/null 2>&1

print "#-----------------------------------------------------------------------"
date
print "#-----------------------------------------------------------------------"
print

print "> logs/installation_list.log"
> logs/installation_list.log

# Parse the command line:
source ~/bin/parse_args.ksh

# Include the debugging script:
source ~/bin/dbg.ksh
if [ $debug == true ]; then
    dbg "$LINENO    dbg.ksh sourced by setup.ksh"
fi

create_python_script() {
    #---------------------------------------------------------------------------
    # Function create_python_script()
    #
    # Purpose:
    #   Create a platform specific version of all python scripts referenced in
    #   ~Projects/*/templates
    #
    # Usage:
    #   create_python_script
    #---------------------------------------------------------------------------
    template=$1
    python_script=$2

    print "\t$template -> $python_script"

    # Use portable shebang for Linux.
    # macOS MUST use hardcoded Miniconda path: #!/usr/bin/env python3 resolves
    # to Homebrew or Apple Python, which carries Tk 8.5 -- incompatible with
    # modern XQuartz and causes immediate abort. Miniconda carries Tk 8.6.15.
    # If Miniconda is reinstalled or moved, update the Darwin shebang below.
    shebang="#!/usr/bin/env python3"
    if [ X"$platform" == X"Darwin" ]
    then
        this_platform=MacOSX
        shebang="#!/Users/steve/miniconda3/bin/python3"
        tksource="tkmacosx"
    else
        this_platform=Linux
        tksource="tkinter"
    fi

    $cat $template |\
        sed -e "s~XXX_SHEBANG~$shebang~" |\
        sed -e "s/XXX_PLATFORM/$this_platform/" |\
        sed -e "s/XXX_TKSOURCE/$tksource/" > $python_script

    print $python_script >> logs/installation_list.log
    print "Installed python_script: $python_script"
} # create_python_script()

add_last_lines() {
    #---------------------------------------------------------------------------
    # Function:
    #   add_last_lines()
    #
    # Purpose:
    #   Add 3 lines to the end of each installed file. This will include the
    #   date on line 2.  Lines 1 and 3 are just comment lines # + 79 "-"s.
    #
    # Usage:
    #   add_last_file installed_file
    #---------------------------------------------------------------------------
	file=$1

	if [ "$file" ==  ~/.exrc -o  "$file" ==  ~/.vimrc ]
	then
		# .exrc and vi don't tolerate normal comment marker '#'. Use '"'.
		last_lines=$(print $final_lines | awk '{gsub(/^#/,"\"")}1')
	elif [ "$file" == ~/.Xresources ]
	then
		# xrdb passes .Xresources through the C preprocessor; '#' is invalid.
		# Use '!' which is the native Xresources comment character.
		last_lines=$(print $final_lines | awk '{gsub(/^#/,"!")}1')
	else
		last_lines=$final_lines
	fi

	# print "last_line:	$last_lines"
	print "Adding last 3 comment lines to file: $file"
	print "$last_lines" >> $file
} # add_last_lines()

prepare_public_file() {
	#---------------------------------------------------------------------------
	# Function:
	#	prepare_public_file()
	#
	# PURPOSE:
	#	prepare_public_file prints a file minus the last 3
	#	lines.	The 3 lines removed are the Last installed trailing lines of
	#	installed files. See final_lines variable.
	#
	#	The file minus the final_lines is copied to a Public folder and used
    #   subsequently in a comparison with a candidate file to determine if it
    #   requires installation or not.
	#
	#   For xtrc, x_path is platform-specific and must not be stored as TBD
	#   in the public copy. Instead, the actual installed x_path from ~/.xtrc
	#   is used so the diff reflects reality and xtrc is only reinstalled when
	#   something other than x_path has genuinely changed.
	#
	# USAGE:
	#	prepare_public_file file full_path
	#---------------------------------------------------------------------------
	typeset -i line_count=0

	file="$1"
    file_path=$(dirname $file)

	if [ ! -f $file ]
	then
		print -n "Skipping prepare_public_file() for file $file."
        print "  No such file."
		return
	fi

	base=$(basename $file)
	if [[ $base == .[^.]* ]]; then
		base=$(print $base | awk '{gsub(/^\./,"")}1')
		target_dir=$public_home
	else
		target_dir=$public_bin
	fi

    if [ X"$file_path" == X"$docs_home_dir" ]
    then
		target_dir=$public_docs
    fi

	line_count=$(wc -l $file | awk '{print $1}')
	line_count=$((line_count - 3))

	# Don't try to reduce a file to less than 1 line.
	if [ $line_count -lt 1 ]
	then
		print "File: $file	less than 4 lines in length."
	else
        print "prepare_public_file() $target_dir/$base"
        if [ $debug == true ]; then
            dbg "$LINENO base:$base target:$target_dir/$base file:$file"
        fi
        if [ X"$base" != X"xtrc" ]; then
            if [ $debug == true ]; then
                dbg "$LINENO base:$base target:$target_dir/$base file:$file"
            fi
            $head -n $line_count $file  > "$target_dir/$base"
        else
            line_count=$((line_count - 1))
            $head -n $line_count $file  > "$target_dir/$base"
            # Use the actual installed x_path from ~/.xtrc (not TBD) so the
            # diff correctly detects only real changes to xtrc content.
            actual_xpath="x_path=$x_path"
            print "$actual_xpath" >> "$target_dir/$base"
            if [ $debug == true ]; then
                msg="$LINENO base:$base target:$target_dir/$base file:$file "
                msg="$msg $actual_xpath"
                dbg "$msg"
            fi
        fi
	fi
}  # prepare_public_file()

backup_install() {
    #---------------------------------------------------------------------------
    # Function:
    #   backup_install()
    #
    # Purpose:
    #   Backup every file that was installed by this script. Then install any
    #   that are missing or that are different than the master source file.
    #
    # Usage:
    #   backup_install path    where $path in ['bin', 'docs', 'dots']
    #---------------------------------------------------------------------------
    path="$1"

    if [ X"$path" == X"bin" ]; then
        installed_path=~/bin
        backup_path=${installed_path}/backup
        public_path=~/Public/bin
    elif [ X"$path" = X"dots" ]; then
        installed_path=~
        backup_path=${installed_path}/backup
        public_path=~/Public/home
    elif [ X"$path" = X"docs" ]; then
        installed_path=~/Documents
        backup_path=${installed_path}/backup
        public_path=~/Public/docs
    else
        print "Unknown path, [$path]"
        exit 1
    fi

    for file in ${path}/*; do
        # Skip stray backup files that may be sitting in this directory
        # (left by an editor, a one-off manual `cp foo foo.bak.<date>`, or
        # some other tool -- cause unconfirmed, found Nov 2026). Without
        # this, a *.bak or *.bak.<timestamp> file is treated exactly like
        # any other source file in $path and gets faithfully reinstalled
        # into $installed_path on every single run, forever -- which is
        # how _speak_impl.sh.bak.20261003_124535 kept reappearing in
        # ~/bin even after being manually deleted from there: deleting the
        # ~/bin copy never touched the copy still sitting in bin/ itself.
        bn_check=$(basename "$file")
        case "$bn_check" in
            *.bak|*.bak.*)
                print "Skipping stray backup file: $file"
                continue
                ;;
        esac

        ts=$(date +%Y_%m_%d-%H:%M:%S)

        if [ $debug == true ]; then
            dbg "$LINENO  path: [$path] file: [$file]"
        fi
        if [ X"$path" = X"dots" ]; then
            dot="."
        else
            dot=""
        fi

        src=$path/$file
        print
        bn=$(basename $file)
        # Backup:
        if [ $debug == true ]; then
            msg="$LINENO: $cp $installed_path/${dot}$bn "
            msg="$msg ${backup_path}/${dot}${bn}.$ts"
            dbg "$msg"
        fi
        $cp ${installed_path}/${dot}${bn} ${backup_path}/${dot}${bn}.$ts

        base=$(basename $file)
        print "prepare_public_file() ${installed_path}/${dot}${base}"
        prepare_public_file ${installed_path}/${dot}${base}

        file=$(print $file | awk '{gsub(/^\./,"")}1')
        base=$(basename $file)
		base=$(print $base | awk '{gsub(/^\./,"")}1')

        # For xtrc, diff against a temp copy with x_path substituted so that
        # the platform-specific x_path=TBD in the repo does not cause a false
        # positive diff on every run.
        if [ X"$base" == X"xtrc" ]; then
            actual_xpath="x_path=$x_path"
            tmp=$(mktemp /tmp/xtrc.XXXXXX)
            sed "s!^x_path=.*!$actual_xpath!" $path/$base > $tmp
            print "diff $tmp $public_path/$base"
            diff $tmp $public_path/$base > /dev/null 2>&1
            return_code=$?
            rm -f $tmp
        else
            print "diff $path/$base $public_path/$base"
            diff $path/$base $public_path/$base > /dev/null 2>&1
            return_code=$?
        fi
        if [ $debug == true ]; then
            dbg "$LINENO   return_code: $return_code"
        fi

        # Install if $src and $public_path differ:
        if [ $return_code -ne 0  ]; then
            if [ $debug == true ]; then
                dbg "$LINENO   file: $file path: $path base: $base"
            fi
            if [ X"$path" == X"dots" ]; then
                if [ $debug == true ]; then
                    dbg "$LINENO file $file path: $path base: $base"
                    print "$cp ${path}/${base} ~/.${base}"
                fi
                if [ "${base}" == "xtrc" ]
                then
                    if [ $debug == true ]; then
                        dbg "$LINENO file:$file path:$path base:$base"
                    fi
                    sed "s!^x_path=.*!x_path=$x_path!" dots/xtrc > ~/.xtrc
                else
                    $cp ${path}/${base} ~/.${base}
                fi
            else
                print "$cp ${path}/${base} ${installed_path}/${base}"
                $cp ${path}/${base} ${installed_path}/${base}
            fi

            print "add_last_lines ${file}"
            add_last_lines ${file}

            if [ $path == "docs" ]; then
                print "chmod 644 $file"
                chmod 644 $file
            else
                print "chmod 755 $file"
                chmod 755 $file
            fi

            print ${file} >> logs/installation_list.log
            print "Installed file: $file"
        fi

        # Remove public_path file to prevent false positive.
        rm $public_path/$base > /dev/null 2>&1
    done
    print
} # backup_install()

set_symbolic_links() {
    #---------------------------------------------------------------------------
    # Function:
    #   set_symbolic_links()
    #
    # Purpose:
    #   Creating symbolic links to sh scripts in ~/bin
    #
    # Usage:
    #   set_symbolic_links
    #---------------------------------------------------------------------------
	print "Creating symbolic links to sh scripts in ~/bin"
	print

	# create symbolic links
	for file in $(ls ~/bin/*.*sh)
	do
		if [ "$file" == ~/bin/ssh-copy-id.ksh ]
		then
			# Excluded: ssh-copy-id.ksh calls the system's own ssh-copy-id
			# internally. Creating a symlink ~/bin/ssh-copy-id -> ssh-copy-id.ksh
			# would cause infinite recursion when the script invokes ssh-copy-id.
			print "No symbolic link will be created for ${file}."
			continue
		fi

		base=$(basename "$file")
		case "$base" in
			_*)
				# Excluded: a leading underscore marks a shared implementation
				# file meant to be sourced by a wrapper (e.g. _speak_impl.sh,
				# sourced by speak.ksh/speak.sh), not invoked directly -- so it
				# gets no extension-stripped symlink of its own. Generic by
				# convention, unlike the ssh-copy-id case above, so a future
				# shared-impl file needs no edit here.
				print "No symbolic link will be created for ${file} (leading underscore = shared implementation file)."
				continue
				;;
		esac

		sym="${file%.*sh}"
		if [ ! -f "$sym" -o ! -h "$sym" ]; then
			print "ln -s ${file} ${sym}"
			ln -s ${file} ${sym}
		fi
	done
} # set_symbolic_links()

# Handle backup and installation file for each file that is not present or that
# has changed since the master source code has changed:
backup_install bin
backup_install docs
backup_install dots

# Create platform specific Python scripts from templates:
print "Create_python_script():"
for template in $(ls templates/*.py.template)
do
    # Remove ".template":
    py_file=$(print $template |\
        sed -e 's!templates/!!' |\
        sed -e 's/.template//')

    prepare_public_file ~/bin/$py_file

    diff bin/$py_file ~/Public/bin/$py_file > /dev/null 2>&1
    if [ $? -ne 0 ]; then
        if [ $debug == true ]; then
            dbg "$LINENO create_python_script $template bin/$py_file"
        fi
        create_python_script $template bin/$py_file
    fi
    # Remove public_path file to prevent false positive.
    rm ~/Public/bin/$py_file > /dev/null 2>&1
done

print

# Make shebang lines for ksh and perl
print source shebang.ksh
source shebang.ksh

# Always set symbolic links
set_symbolic_links

install_claude_md() {
    #---------------------------------------------------------------------------
    # Function:
    #   install_claude_md()
    #
    # Purpose:
    #   Keep ~/.claude/CLAUDE.md (Claude's standing instructions) in step with
    #   the master copy in this repo, claude/CLAUDE.md. Not done through
    #   backup_install: that appends "#---" trailer lines, which Markdown
    #   would render as headings, and dots/ only installs as ~/.<name>.
    #
    #   Claude usually edits ~/.claude/CLAUDE.md directly, so this works both
    #   ways, using ~/.claude/.CLAUDE.md.installed (the last version
    #   installed or copied) to tell which side changed:
    #     repo changed (e.g. after git pull)  -> install it to ~/.claude
    #     ~/.claude changed (local edit)      -> copy it into the repo; commit it
    #     both changed                        -> touch nothing; show the diff
    #   With no record yet (first run on a machine), the repo copy wins and
    #   the old ~/.claude/CLAUDE.md is backed up to ~/.claude/backup/.
    #
    # Usage:
    #   install_claude_md
    #---------------------------------------------------------------------------
    typeset repo=claude/CLAUDE.md
    typeset home=~/.claude/CLAUDE.md
    typeset last=~/.claude/.CLAUDE.md.installed
    typeset bdir=~/.claude/backup
    typeset ts=$(date +%Y_%m_%d-%H:%M:%S)

    print "install_claude_md():"
    [[ -f $repo ]] || { print "\t$repo not in repo -- skipped."; return; }
    mkdir -p ~/.claude $bdir

    if [[ ! -f $home ]]; then
        $cp $repo $home && $cp $repo $last
        print $home >> logs/installation_list.log
        print "\tInstalled $home (none was there)."
    elif cmp -s $repo $home; then
        cmp -s $repo $last 2>/dev/null || $cp $repo $last
        print "\t$home is up to date."
    elif [[ ! -f $last ]]; then
        $cp $home $bdir/CLAUDE.md.$ts
        $cp $repo $home && $cp $repo $last
        print $home >> logs/installation_list.log
        print "\tFirst install on this machine: repo copy installed to $home."
        print "\tPrevious version backed up to $bdir/CLAUDE.md.$ts"
    elif cmp -s $home $last; then
        $cp $home $bdir/CLAUDE.md.$ts
        $cp $repo $home && $cp $repo $last
        print $home >> logs/installation_list.log
        print "\tRepo copy changed: installed to $home (backup in $bdir)."
    elif cmp -s $repo $last; then
        $cp $home $repo && $cp $home $last
        print "$PWD/$repo" >> logs/installation_list.log
        print "\t$home was edited here: copied into $repo."
        print "\tCommit and push it, e.g.: git_push.ksh (repository SS)"
    else
        print "\tWARNING: both $home and $repo changed since the last install."
        print "\tNothing was changed. Merge them by hand, then rerun setup.ksh:"
        diff $repo $home | sed 's/^/\t/'
    fi
} # install_claude_md()

install_claude_md

print
print $line
print "Installation Report"
if [ ! -s $log ]; then
    print -n "Based on the inspection of all target files, "
    print "nothing required installation."
else
    cat $log
fi
print $line

print
print $line
date
print $line
print
print "debug:$debug"
if [ $debug == true ]; then
    dbg "$LINENO    $0 completed"
fi
