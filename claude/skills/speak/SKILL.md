---
name: speak
description: Turn the spoken replies on or off in this tab
argument-hint: on | off | stop
disable-model-invocation: true
---

`claude/hooks/speak-replies.py` answers this command before it gets here, so it costs no turn. Reading
this means the hook did not run: run `speak $ARGUMENTS` (`speak on` without arguments), and say in one
line what it printed and that the hook is not working.
