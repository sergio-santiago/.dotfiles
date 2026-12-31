---
name: shh
description: Skip what is being said out loud, on Ctrl+Q
disable-model-invocation: true
---

`claude/hooks/speak-replies.py` answers this command before it gets here, so it costs no turn. Reading
this means the hook did not run: run `speak skip`, and say in one line that the hook is not working.
