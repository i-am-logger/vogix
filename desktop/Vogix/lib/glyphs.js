.pragma library
// The named marks (VDL4), Vogix/Glyphs' data: each an SVG path in a 24-unit
// box, stroked by Components/Glyph. A mark is drawn, never a font codepoint,
// so a missing font cannot turn it into an empty square. The set is closed:
// an unknown name is logged and draws nothing.

var box = 24;
var stroke = 1.5;

var paths = {
    "launcher": "M4 4h4v4H4z M10 4h4v4h-4z M16 4h4v4h-4z M4 10h4v4H4z M10 10h4v4h-4z M16 10h4v4h-4z M4 16h4v4H4z M10 16h4v4h-4z M16 16h4v4h-4z",
    "menu": "M4 6h16 M4 12h16 M4 18h16",
    "power": "M12 3v9 M7.05 6.05A7 7 0 1 0 16.95 6.05",
    "bell": "M6 17v-6a6 6 0 0 1 12 0v6l2 2H4z M10 21h4",
    "speaker": "M4 9h4l5-4v14l-5-4H4z M16 9a4 4 0 0 1 0 6 M18.5 6.5a7.5 7.5 0 0 1 0 11",
    "speaker-muted": "M4 9h4l5-4v14l-5-4H4z M16 9l5 6 M21 9l-5 6",
    "microphone": "M9 5a3 3 0 0 1 6 0v6a3 3 0 0 1-6 0z M5 11a7 7 0 0 0 14 0 M12 18v3",
    "microphone-muted": "M9 5a3 3 0 0 1 6 0v6a3 3 0 0 1-6 0z M5 11a7 7 0 0 0 14 0 M12 18v3 M4 4l16 16",
    "wifi": "M2 9a15 15 0 0 1 20 0 M5 12.5a10 10 0 0 1 14 0 M8.5 16a5 5 0 0 1 7 0 M12 20h0.01",
    "contrast": "M12 3a9 9 0 1 0 0 18a9 9 0 1 0 0-18z M12 3v18",
    "brightness": "M12 7a5 5 0 1 0 0 10a5 5 0 1 0 0-10z M12 7v10 M12 2v2 M12 20v2 M2 12h2 M20 12h2 M4.9 4.9l1.4 1.4 M17.7 17.7l1.4 1.4 M4.9 19.1l1.4-1.4 M17.7 6.3l1.4-1.4",
    "sun": "M12 8a4 4 0 1 0 0 8a4 4 0 1 0 0-8z M12 2v2 M12 20v2 M2 12h2 M20 12h2 M4.9 4.9l1.4 1.4 M17.7 17.7l1.4 1.4 M4.9 19.1l1.4-1.4 M17.7 6.3l1.4-1.4",
    "moon": "M20 14.5A8 8 0 1 1 9.5 4a6.5 6.5 0 0 0 10.5 10.5z",
    "cloud": "M7 18h10a4 4 0 0 0 0-8a6 6 0 0 0-11.5 1.5A3.5 3.5 0 0 0 7 18z",
    "rain": "M7 15h10a4 4 0 0 0 0-8a6 6 0 0 0-11.5 1.5A3.25 3.25 0 0 0 7 15z M8 18l-1 3 M12 18l-1 3 M16 18l-1 3",
    "snow": "M7 15h10a4 4 0 0 0 0-8a6 6 0 0 0-11.5 1.5A3.25 3.25 0 0 0 7 15z M8 19h0.01 M12 19h0.01 M16 19h0.01 M10 22h0.01 M14 22h0.01",
    "disk": "M4 6a8 3 0 1 0 16 0a8 3 0 1 0-16 0z M4 6v12a8 3 0 0 0 16 0V6"
};
var names = Object.keys(paths);

function path(name) {
    if (paths[name] === undefined) {
        console.error("Glyphs: no mark named " + name);
        return "";
    }
    return paths[name];
}
