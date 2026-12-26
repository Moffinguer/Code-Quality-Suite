"""Split a command line into simple commands, the way a shell reads it (Bash or PowerShell).

Only what the guard needs: quotes, escapes, separators, redirections, comments, here documents
and command substitutions. Nothing is executed or expanded.
"""

from typing import NamedTuple

SEPARATORS = ";&|\n"


class Command(NamedTuple):
    """One simple command: its words, and the files its output is redirected to."""

    words: list
    writes: list


# why: these two markers bracket a subshell, so a `cd` inside it does not leak out
OPEN = Command(["("], [])
CLOSE = Command([")"], [])


class Lexer:
    """One pass over a command line; `commands` holds the result in execution order."""

    def __init__(self, text: str, powershell: bool = False) -> None:
        """Read the whole text.

        Args:
            text: the command line.
            powershell: True for PowerShell quoting (the escape character is the backtick).
        """
        self.text = text
        self.pos = 0
        self.powershell = powershell
        self.escape = "`" if powershell else "\\"
        self.commands: list = []
        self.heredocs: list = []
        self.words: list = []
        self.writes: list = []
        self.word: str | None = None
        self.redirect = ""
        self.scan("")

    def add(self, piece: str) -> None:
        """Append text to the current word, starting one if needed."""
        self.word = piece if self.word is None else self.word + piece

    def end_word(self) -> None:
        """Close the current word and file it as argument, redirection target or delimiter."""
        if self.word is None:
            return
        if self.redirect == "<<":
            self.heredocs.append(self.word)
        elif self.redirect == ">":
            self.writes.append(self.word)
        elif not self.redirect:
            self.words.append(self.word)
        self.word, self.redirect = None, ""

    def end_command(self) -> None:
        """Close the current simple command."""
        self.end_word()
        if self.words or self.writes:
            self.commands.append(Command(self.words, self.writes))
        self.words, self.writes, self.redirect = [], [], ""

    def skip_heredocs(self) -> None:
        """Jump over the bodies of the here documents announced on the line just ended."""
        while self.heredocs:
            delimiter = self.heredocs.pop(0)
            while self.pos < len(self.text):
                end = self.text.find("\n", self.pos)
                end = len(self.text) if end < 0 else end
                line, self.pos = self.text[self.pos : end], end + 1
                if line.strip() == delimiter:
                    break

    def nested(self, closer: str, opener: int) -> str:
        """Lex a subshell or substitution up to closer and return its source text."""
        outer = (self.words, self.writes, self.word, self.redirect)
        self.words, self.writes, self.word, self.redirect = [], [], None, ""
        self.commands.append(OPEN)
        self.scan(closer)
        self.commands.append(CLOSE)
        self.words, self.writes, self.word, self.redirect = outer
        return self.text[opener : self.pos]

    def substitution(self) -> bool:
        """Consume a `$(...)` or backtick substitution at the position, if there is one."""
        start = self.pos
        if self.text.startswith("$(", start):
            self.pos += 2
            self.add(self.nested(")", start))
        elif self.text[start] == "`" and not self.powershell:
            self.pos += 1
            self.add("$(" + self.nested("`", start))
        else:
            return False
        return True

    def quoted(self, quote: str) -> None:
        """Consume a quoted string whose opening quote was just read."""
        self.add("")
        while self.pos < len(self.text):
            char = self.text[self.pos]
            following = self.text[self.pos + 1 : self.pos + 2]
            if char == quote:
                self.pos += 1
                return
            if quote == '"' and char == self.escape and following and following in '"\\$`\n':
                self.add(following.strip("\n"))
                self.pos += 2
            elif quote != '"' or not self.substitution():
                self.add(char)
                self.pos += 1

    def here_string(self) -> bool:
        """Consume a PowerShell here-string at the position, if there is one."""
        head = self.text[self.pos : self.pos + 2]
        if not self.powershell or head not in ("@'", '@"'):
            return False
        end = self.text.find("\n" + head[1] + "@", self.pos + 2)
        end = len(self.text) if end < 0 else end
        self.add(self.text[self.pos + 2 : end])
        self.pos = end + 3
        return True

    def operator(self, char: str) -> None:
        """Handle a redirection character already consumed."""
        if self.word is not None and self.word.isdigit():
            self.word = None
        self.end_word()
        same = self.text[self.pos : self.pos + 1]
        if char == "<":
            self.redirect = "<<" if same == "<" else "<"
            if self.text.startswith("<<", self.pos):
                self.redirect, self.pos = "<", self.pos + 2
            elif same == "<":
                self.pos += 2 if self.text.startswith("<-", self.pos) else 1
            return
        self.redirect = ">"
        if same in (">", "|"):
            self.pos += 1
        elif same == "&":
            self.pos += 1
            # why: `2>&1` duplicates a descriptor and writes no file
            if self.text[self.pos : self.pos + 1].isdigit():
                self.redirect = "<"

    def step(self, char: str) -> None:
        """Handle one character outside quotes, already consumed."""
        if char in "'\"":
            self.quoted(char)
        elif char == self.escape:
            following = self.text[self.pos : self.pos + 1]
            self.pos += 1
            if following != "\n":
                self.add(following)
        elif char == "#" and self.word is None:
            end = self.text.find("\n", self.pos)
            self.pos = len(self.text) if end < 0 else end
        elif char in "<>":
            self.operator(char)
        elif char == "&" and self.text[self.pos : self.pos + 1] == ">":
            self.end_word()
        elif char == "(" and self.word is None:
            self.end_command()
            self.nested(")", self.pos)
        elif char in SEPARATORS or char == ")":
            self.end_command()
            if char == "\n":
                self.skip_heredocs()
        elif char.isspace():
            self.end_word()
        else:
            self.add(char)

    def scan(self, closer: str) -> None:
        """Read characters until closer (or the end of the text)."""
        while self.pos < len(self.text):
            if closer and self.text[self.pos] == closer:
                self.pos += 1
                break
            if not self.here_string() and not self.substitution():
                char = self.text[self.pos]
                self.pos += 1
                self.step(char)
        self.end_command()


def split(text: str, powershell: bool = False) -> list:
    """Return the simple commands of a command line, subshell markers included.

    Args:
        text: the command line.
        powershell: True to read it with PowerShell quoting.

    Returns:
        list[Command]: in execution order.
    """
    return Lexer(text, powershell).commands
