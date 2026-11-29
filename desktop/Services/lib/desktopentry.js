// The Exec key's field codes (Desktop Entry Specification 1.5, "The Exec
// key"), for the launcher, which starts an app with no files or URLs (LD2z):
// %f %F %u %U are removed, %i becomes "--icon <Icon>" (nothing when there is
// no icon), %c the app's name, %k the desktop file's location, %% a percent
// sign; a deprecated or unknown code is removed.
.pragma library

const REMOVED_ARGUMENTS = ["%f", "%F", "%u", "%U", "%d", "%D", "%n", "%N", "%v", "%m"];
const ICON_ARGUMENT = "%i";
const ICON_FLAG = "--icon";

function commandWithoutFieldCodes(command, name, icon, location) {
    const out = [];
    for (const argument of command) {
        if (REMOVED_ARGUMENTS.includes(argument))
            continue;
        if (argument === ICON_ARGUMENT) {
            if (icon)
                out.push(ICON_FLAG, icon);
            continue;
        }
        out.push(argument.replace(/%(.)/g, (whole, code) => {
            switch (code) {
            case "%": return "%";
            case "c": return name;
            case "k": return location;
            default: return "";
            }
        }));
    }
    return out;
}

// Every launch the launcher makes runs as a transient unit in the user's
// app.slice, the same wrap vogix input uses for an exec binding (LD2y): it
// never inherits the desktop's CPU weight and takes the user manager's
// environment; its output goes to the journal.
const APP_SLICE_UNIT = ["systemd-run", "--user", "--slice=app.slice", "--collect", "--quiet"];
const WORKING_DIRECTORY_FLAG = "--working-directory=";
const END_OF_OPTIONS = "--";
const TERMINAL_COMMAND_FLAG = "-e";

function appSliceCommand(command, workingDirectory) {
    const unit = APP_SLICE_UNIT.slice();
    if (workingDirectory)
        unit.push(WORKING_DIRECTORY_FLAG + workingDirectory);
    return unit.concat([END_OF_OPTIONS], command);
}

// A desktop entry's command, field codes handled, through `terminal` when the
// entry asks for one.
function entryCommand(command, name, icon, runInTerminal, terminal) {
    const stripped = commandWithoutFieldCodes(command, name, icon, "");
    return runInTerminal ? [terminal, TERMINAL_COMMAND_FLAG].concat(stripped) : stripped;
}
