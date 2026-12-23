# Horion: how agents work here

Horion is a macOS calendar app in Swift. Luis builds it with agents and does not read the code. Luis captures ideas, decides designs and the structure of the app, looks at the PR and merges.

## At the start of a thread

1. Say in your first line which path you take: **Fix**, **Visual change** or **Project**. Luis can change the path with one word.
2. One thread, one ticket, one PR.
3. Every thread has a ticket. Tickets are in Plane, not in GitHub issues. `scripts/ticket.py` does it all: `list`, `show`, `new`, `start`.
    - Fix: if there is no ticket, create one yourself with `--path fix`.
    - Visual change or Project: propose a title and two or three lines of content. Create the ticket when Luis says yes (`--path visual` or `--path project`).
    - Run `scripts/ticket.py start HORION-<n>` when you begin. Put `Ticket: HORION-<n>` in the PR.

## The three paths

**Fix.** A bug, or a small UI change with one clear answer. Build it, check it, open the PR with a screenshot before and after, or a video when motion matters. No mockup and no questions.

**Visual change.** You can see it, and there is more than one good answer.
- Use the designr skill.
- Start from `design/current/`: the mockup of the app as it is now. First compare it with fresh screenshots of the app. Fix where they differ. Then make the options on top of it.
- First show 2 or 3 different approaches. Choose them by what is easiest to use and what fits the rest of the app best. Say for each one why. Then show options per element.
- When Luis sends picks, lock them. If he says to keep going, make the next round. Otherwise build. Do not ask again.
- The PR that builds the change also updates `design/current/`, deletes the round's HTML and pictures, and keeps only its `DECISIONS.md`. So the next round starts from the app as it is then.

**Project.** A big feature. It needs a plan before anyone builds.
1. Say what it is, which milestone it belongs to and which area of the app it changes.
2. Grill Luis with the grilling skill until the plan is clear: what it does, the cases at the edges, and the structure (which part owns what, what talks to what). Ask only about things that are expensive to change later. Swift patterns and types are your decision.
3. Write the result into the project's ticket: `scripts/ticket.py body HORION-<n> <file>`.
4. Make mockups as in "Visual change", when the project has a visual part.
5. Split the work into tickets under the project's ticket (`--parent HORION-<n>`). Start one new T3 Code thread per ticket, with the ticket as its brief. Luis works in those threads.
6. This thread stays the project thread. Keep the project's ticket up to date as the tickets merge.

Read the code before you ask. Never ask what you can look up.

## Scope

- Work on your ticket only.
- If Luis asks for something outside the ticket, say so and propose a new ticket with a title and rough contents. Do it in this thread only when Luis says "do it here".
- Do not add features that nobody asked for.

## Check before you open the PR

1. `scripts/verify.sh --fast` passes. Run the full `scripts/verify.sh` when you changed the app bundle or the packaging.
2. A different agent reviews the diff. Tell it to find bugs and to find ways to make the change smaller. Fix what it finds, or say why not.
3. Write every finding to `findings/<branch-name>.md`, fixed or not. The format is in `findings/README.md`.
4. Tests:
    - A bug in logic (recurrence, time zones, overlap, sync): add one test that fails without the fix.
    - A visual bug: no new test.
    - A feature: test its rules, not its views.
5. If your ticket fixes a bug that an earlier check did not catch, add one line to the findings file that says why the check missed it.
6. Real clicks and keys: `scripts/ui-check.sh` starts the built app on demo data and uses it like a person, through Cua (all checks: about 5 minutes; one by name: seconds). Run it when your ticket changes how something is clicked, dragged, scrolled or reached by keys, and add a check for your change: a short file in `scripts/ui/checks/` that finds its targets by accessibility name. Give every new button, switch and event a name (`Views/Accessibility.swift`). It moves the real mouse, so it runs only when nobody touched the Mac for 5 minutes. If it exits with 3, Cua is not set up on this Mac: say in the PR that it was not tested with real input.
7. Start builds, tests and Horion itself only through the scripts. They wait in a line (one on a Mac with less than 24 GB of memory, three on a larger one, and ui-check always alone on the screen). A script that waits prints one line and is not stuck. While you work, build with `scripts/build-app.sh --debug`: seconds after a small change, where the release build takes minutes. To start the built app use `scripts/app.sh <flags>`; for a picture that does not touch the screen, `scripts/app.sh --snapshot <state> --out <file>`. To run one test, for example to see it fail without the fix, use `scripts/test.sh --filter <name>`. Never run `swift build`, `swift test` or `build/Horion.app/...` by hand: that skips the line.

## The PR

Luis reads only the PR. It must make sense without the thread.

- Use the PR template. Use plain words and short sentences. Each block has at most 5 lines.
- Something Luis can see changed: put a screenshot before and after into the PR text. Upload the pictures with `gh pr comment --attach <file>` and use their links in the PR text.
- When motion matters (a drag, an animation, a row of key presses): add a video. `scripts/ui-check.sh --video <check> <out.mp4>` records a check. Upload it with `gh pr comment --attach <file>` and put its link on a line of its own under "Before and after".
- Do not commit screenshots or videos to the repo.
- Say under "How it was checked" what you did not test.
- Luis asks for changes in a new thread. After the change, rewrite the PR body so that it describes the PR as it is now.
- The check `PR rules` checks the ticket line, the findings file, new pictures or videos and the 500-line rule. Run it before you open the PR: `scripts/pr-check.py --body-file <your PR text>`.
- A PR can merge when the check `verify` passes. CodeRabbit reviews the PR, but it does not block a merge. Do not wait for it. Its open comments go into a follow-up PR.

## Code

- The rules that a machine checks are in `scripts/verify.sh`. Do not weaken a check to make it pass.
- If your change makes a file longer than 500 lines, split the file or give the reason in the PR. No file is longer today; an exception goes into the list in `scripts/verify.sh`.
- Never delete files with `rm`. Use `trash <path>`. Only a script may `rm` what it made itself (build output, temp files).
