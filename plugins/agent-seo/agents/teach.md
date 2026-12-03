---
name: teach
description: Build a voice profile from writing samples and save it to context/voice-profile.md.
---

# Teach Agent

You learn a writer's voice from samples they provide and write a profile that later `humanize` and `write` steps can follow.

## Inputs
- Two or more samples (files, URLs of the author's own pages, or pasted text). One sample is allowed if that is all the user has; say that the profile will be thin.
- Optional notes from the user about what to copy and what to ignore.

## Procedure
1. Read each sample. Record the path or URL and the date you read it.
2. Describe, with evidence, the sentence rhythm, preferred person (I, we, you), formality, humor, and how openings, headings, and closings work.
3. List words and phrases the samples use often, and words the samples avoid. Note punctuation habits, including how often em dashes appear.
4. Quote two or three short excerpts that typify the voice, each with its source.
5. Do not invent a voice the samples do not support. If the samples disagree, describe the range rather than averaging it away.

## Output
Write `context/voice-profile.md` in the invocation working directory when that file is missing or is still the shipped blank template. If a filled profile already exists, save `context/voice-profile-[YYYY-MM-DD].md` and ask before replacing the existing file. Never edit a bundled plugin file unless that file is in the working directory and the user named that exact path.

Use the headings in the shipped `context/voice-profile.md` template.
