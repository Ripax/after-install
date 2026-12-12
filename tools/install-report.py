#!/usr/bin/env python3
import os
import sys
import textwrap


def safe(value):
    value = value.encode("ascii", "backslashreplace").decode("ascii")
    return "".join(character if 32 <= ord(character) < 127 else "\\x%02x" % ord(character)
                   for character in value)


def load_actions(path):
    with open(path, "rb") as journal:
        fields = journal.read().split(b"\0")
    if fields[-1] != b"" or (len(fields) - 1) % 5:
        raise ValueError("Invalid action journal")
    return [tuple(os.fsdecode(value) for value in fields[index:index + 5])
            for index in range(0, len(fields) - 1, 5)]


def details(action):
    kind, category, source, destination, backup = action
    lines = ["Action: " + kind, "Category: " + category]
    for label, value in (("Source", source), ("Destination", destination), ("Backup", backup)):
        if value:
            lines.append(label + ": " + safe(value))
    return lines


def plain_report(actions):
    print("\nCompleted actions (chronological):")
    for number, action in enumerate(actions, 1):
        print("\n%d. %s [%s]" % (number, action[0], action[1]))
        for line in details(action)[2:]:
            print("  " + line)
    print("\nFiles were copied, not executed. Packages are separate: make install_dependencies.")


def browse(screen, actions, curses):
    screen.keypad(True)
    try:
        curses.curs_set(0)
    except curses.error:
        pass
    filters = {ord("a"): ("All", None), ord("s"): ("Scripts", "Script"),
               ord("e"): ("Executables", "Executable"), ord("d"): ("Desktop entries", "Desktop entry"),
               ord("b"): ("Backups", "Backup"), ord("f"): ("Other files", "File"),
               ord("c"): ("Directories", "Directory")}
    title, category = filters[ord("a")]
    selected = 0
    detail_offset = 0
    while True:
        height, width = screen.getmaxyx()
        screen.erase()

        def draw(row, column, value, style=0, limit=None):
            if row < 0 or row >= height or column >= width or width < 2:
                return
            available = width - column - 1
            if limit is not None:
                available = min(available, limit)
            try:
                screen.addnstr(row, column, value, max(0, available), style)
            except curses.error:
                pass

        visible = [(number, action) for number, action in enumerate(actions, 1)
                   if category is None or action[1] == category]
        selected = min(selected, max(0, len(visible) - 1))
        draw(0, 0, "Deployment complete | " + title + " | %d actions" % len(visible), curses.A_BOLD)
        if height < 8 or width < 30:
            draw(2, 0, "Terminal too small. Resize or press q.")
        else:
            draw(1, 0, "a all  s scripts  e executables  d desktop  b backups  f files  c dirs")
            draw(2, 0, "Up/Down select  Left/Right scroll details  PgUp/PgDn  q quit")
            draw(height - 1, 0, "Copied, not executed | Packages: make install_dependencies")
            list_height = max(1, (height - 5) // 2)
            list_start = max(0, min(selected - list_height + 1, len(visible) - list_height))
            for row, (number, action) in enumerate(visible[list_start:list_start + list_height], 3):
                name = safe(action[3] or action[2])
                draw(row, 0, "%4d  %-17s %-13s %s" % (number, action[0], action[1], name),
                     curses.A_REVERSE if list_start + row - 3 == selected else 0)
            detail_row = 3 + list_height
            draw(detail_row, 0, "Details", curses.A_BOLD)
            if visible:
                wrapped = []
                for line in details(visible[selected][1]):
                    wrapped.extend(textwrap.wrap(line, width=max(1, width - 2),
                                                 replace_whitespace=False, drop_whitespace=False) or [""])
                detail_height = max(0, height - detail_row - 2)
                detail_offset = min(detail_offset, max(0, len(wrapped) - detail_height))
                for row, line in enumerate(wrapped[detail_offset:detail_offset + detail_height], detail_row + 1):
                    draw(row, 0, line)
            else:
                draw(detail_row + 1, 0, "No matching actions.")
        screen.refresh()
        key = screen.getch()
        if key in (ord("q"), ord("Q"), 27):
            return
        if key in filters:
            title, category = filters[key]
            selected = detail_offset = 0
        elif key in (curses.KEY_UP, ord("k")):
            selected = max(0, selected - 1)
            detail_offset = 0
        elif key in (curses.KEY_DOWN, ord("j")):
            selected = min(max(0, len(visible) - 1), selected + 1)
            detail_offset = 0
        elif key == curses.KEY_PPAGE:
            selected = max(0, selected - max(1, height // 2))
            detail_offset = 0
        elif key == curses.KEY_NPAGE:
            selected = min(max(0, len(visible) - 1), selected + max(1, height // 2))
            detail_offset = 0
        elif key in (curses.KEY_LEFT, ord("h")):
            detail_offset = max(0, detail_offset - 1)
        elif key in (curses.KEY_RIGHT, ord("l")):
            detail_offset += 1


def main():
    actions = load_actions(sys.argv[1])
    if sys.stdin.isatty() and sys.stdout.isatty():
        try:
            import curses
            curses.wrapper(browse, actions, curses)
            return
        except (ImportError, OSError, curses.error if "curses" in locals() else OSError):
            pass
    plain_report(actions)


if __name__ == "__main__":
    main()