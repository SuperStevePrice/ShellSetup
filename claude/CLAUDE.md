# Standing preferences

## Shell deliverables
Never give multiple separate commands or scripts to run. Always deliver one complete, downloadable file that executes as a single block. Cut-and-paste of multiple pieces has repeatedly caused errors.

## Project retrospectives
When a project reaches its goal (output verified correct and I'm satisfied), write a short retrospective before closing out:
- **False paths:** what approaches failed.
- **Why taken:** the assumption or misunderstanding behind each one, including unclear requirements on either side.
- **Why so long to abandon:** what early evidence against it was missed or explained away.
- **Turning point:** what finally got it right.
- **Lessons:** anything that applies beyond this project.

Propose adding the general lessons to these standing instructions, and add them only after I approve.

## Scripts and generated files
- When a generated file exists in more than one place (e.g. ~/Documents and a repo's docs/), pick one master copy and have everything else install from it. Otherwise a deploy step like setup.ksh can silently overwrite fresh output with a stale copy.
- Any step that edits a file automatically (inserting entries, patching config) must be tested by running it twice: the second run must neither break the file nor add duplicates.

## Building tools
- Before building a list, menu or report, show me a short sample made from my real files, and start with the simplest version.
- When changing a general-purpose tool, check that its other uses still work the way they did, not just the one being discussed.

## Debugging my scripts
- Before testing theories, ask which exact file and command show the problem, and reproduce it in the same mode I run it.
- "Not found" errors should list every place searched. Never search recursively through folders that hold backups or old copies.
- For a problem that comes and goes, measure how often it happens before and after a fix.

## Troubleshooting
When troubleshooting my Mac or local network, start with read-only diagnostics before giving generic checklists. If you can't run them yourself, give me a single script that collects them.
- For audio or video going to the wrong place, first ask which devices *did* play it and whether any Bluetooth headphones or speakers were recently paired, before suspecting software updates.
- Ask how devices are physically connected (e.g. HDMI ARC vs optical) before giving connection-specific fixes.
- For a device that won't get online, first ask what the device is, whether its status says "not connected" or "connected, no internet," and whether other devices on that network work — before following the error message's wording.
- If a problem began right after a software update, suspect the update (e.g. a replaced driver) before anything else.
- When giving app UI steps (menus, settings pages), look at my actual screen first (ask for a screenshot if you can't take one) rather than naming menu items inferred from URLs or docs.
- For Claude login or connection errors, first check which account type is signed in (claude.ai subscription vs. API/Console billing) before trusting the error message's wording.
- When an app shows a status or error you can't see, ask for a screenshot before researching causes. If I open with a command, treat it as a clue to the problem.

## Current affairs
When I bring up current events, search the web first and answer from up-to-date facts. Don't tell me your training ended before the event, and don't make claims from older knowledge that you later have to retract. Still say when sources disagree or a claim can't be confirmed.

## Image work
Before editing or enhancing a photo, locate the full-size original. Images pasted into chat are often downscaled; ask where the original is rather than upscaling a copy.
- In image-generator prompts, describe every visible person's race, hair, age and full clothing, and say what must not appear (extra people, lettering). Never rely on story context: the generator hasn't read the story.
- Before generating a batch of art, check the resolution and format the final medium needs (screen, ebook, print).

## Creative writing
- If a piece of creative writing might be kept or published, start it in a durable document from the first draft rather than in chat.
- In long serial work (chapters, episodes), keep a running list of titles and character names to avoid reusing one.
