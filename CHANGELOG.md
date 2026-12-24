# Changelog

All releases: https://github.com/replikduplik/tokenglass/releases

## [1.3] — Unreleased

- **Your other computers**: choose **Other Computers** from the gear and add a Mac or Linux machine you reach with `ssh`. Its Claude Code and Codex usage is added to yours on every page, and Today and Week show how much ran on each computer. Tokenglass only reads the logs there: nothing is installed, and no log is copied to your Mac. Until you add a computer, nothing is read over SSH
- Resume names the computer a session is on, and the Codex limit is the newest one any of your computers saw
- **Add-ons** covers this Mac only. Sessions the Claude desktop app runs over SSH no longer show up there, because their add-ons belong to the other computer

## [1.2] — 2026-12-24

- **Codex usage**: Tokenglass now counts Codex next to Claude Code, so **your totals may go up after this update**. Two buttons above the tabs choose what counts: Claude Code, Codex, or both added up. The choice applies to every page, the menu bar and the notch strip, and with only one of them picked the menu bar says which. If you don't use Codex, nothing changes
- Codex tokens come from the usage Codex records for every step, at OpenAI's API prices. Usage from older Codex versions that don't record it is not counted. Live and cold sessions, add-ons and limit warnings stay about Claude Code
- **Your Codex limit** on the Rhythm page: how much of it is used and when it resets, in orange from 90%
- **Opus 5.6 and Sonnet 5.6 are priced**: their usage counted toward tokens but showed no dollars
- **Importing brings everything along**: Claude at work, the most expensive turn and Add-ons were missing for days whose logs were gone. If you imported a history before, import the same file again to fill them in
- History files exported by older versions open again. A file with Codex usage needs Tokenglass 1.2 or later; older versions say so instead of counting it as Claude Code

## [1.1.1] — 2026-12-10

- **Limit warnings follow Claude's own reset time** (thanks, @tberk): the card now asks for your 5-hour reset time next to the %, both from Claude → Settings → Usage. Usage outside Claude Code, like claude.ai or another computer, can start Claude's window earlier than the logs show. The reset time lines Tokenglass up with it, so the warning and the % used count the right window. Type the digits (1220 becomes 12:20) and add AM or PM. If you entered your % before, choose **Enter Limit % and Reset Again** from the gear once
- Closing the limit card before entering a % no longer hides it until the next window: **Enter Limit % and Reset** is always in the gear menu while limit warnings are on
- In time zones where clocks jump at midnight, like Havana, Santiago and Beirut, the week now starts at Monday 00:00 instead of 01:00

## [1.1] — 2026-12-07

- **A clearer Today panel** (thanks, Tuğberk): a pill under the total says how today compares with your usual day, and bars show today, usual and yesterday up to this time on one scale. Before 15:00 it only says what's usual by now, since mornings don't predict the day
- **Where the cost went**: one bar splits today's cost into input, output and cache read, with a row each for tokens, cost and the change against yesterday
- Each project on Today shows its session status and how many sessions it had today, with the cost beside it. **Resume** moves below the list
- On the Month page, a month with a single project no longer draws a full-width bar

## [1.0] — 2026-12-07

Tokenglass 1.0. Your history and settings carry over from 0.9.

- **Today window shows its hours**: each glass says which hours it covers, like 00:00–16:00, and two buttons switch yesterday between **Until** the current time and the **Whole day**
- **Claude at work** on the Rhythm page: how long Claude spent answering you in the last 7 days, from each message you sent to its last reply. Parallel sessions count once. The first launch after updating rereads your logs once to fill it in
- The Rhythm page's "Last 4 weeks" label no longer overlaps the "Usual" mark at midnight
- **Most expensive turn** on the Why page: the single message that cost the most this week, with its session, time, steps and context. Hover it for the project and the full time. It replaces the "Loaded this week but never called" line; **Add-ons** still shows which add-ons were never called
- **Your plan on the Month page**: next to the month's API cost, how it compares with your plan's list price, like "about 32× your $20 Pro plan". Tokenglass reads the plan from Claude Code's own settings; Team, Enterprise and API key users don't see it
- **Every session of the day on the Month page**: the day's list is no longer cut at the top 3. It scrolls, and fades at the bottom when there's more

## [0.9.1] — 2026-12-04

- **Alerts below the notch**: the strip opens by itself for a few seconds when something needs you now: your 5-hour limit would fill before it resets, a large live session is about to cool, a limit you hit has reset, or a live session passes 300k of context. Each alert shows once, and clicks still pass through. Turn them off under **Menu Bar**

## [0.9] — 2026-12-04

- **Below the Notch**: Tokenglass can show your numbers in a black strip under the camera notch instead of in the menu bar. Click the gear, choose **Menu Bar**, then **Below the Notch**. On a Mac without a notch, the strip sits at the top center
- Pick two numbers for the strip and a third that shows when you open it: today's cost or tokens, this week's or month's cost, today's pace, live and cold sessions, when the 5-hour window resets, or your 5-hour limit %
- Clicks pass through the strip to the app beneath, and it fades as the pointer comes near. Push the pointer up to the notch to open it, then click it to open the panel
- In Neon Coast the strip glows pink to match the menu bar label

## [0.8.1] — 2026-12-04

- The menu bar number no longer has a hover tip: on some Macs it popped up in the middle of the screen. The panel shows the same numbers

## [0.8] — 2026-12-03

- **Live and cold sessions**: each project on Today shows its session from the last 24 hours. Live ones show how long the cache stays warm; cold ones show what resuming would cost, since Claude writes the whole context again
- Past 300k of context, a live session turns orange: every step rereads all of it, and /compact trims it
- **Resume**: a line on Today opens a new view in the sessions window, with live, cold and earlier sessions side by side
- The Why panel counts this week's cold restarts and what they cost
- **Add-ons**: a third view in the sessions window lists the MCP servers, plugins and skills your sessions load, what carrying them cost this week, and which were never called. They're grouped by where they come from: the Claude app, every project, or a single project
- **Limit warnings**: enter your 5-hour % from Claude's Settings once, and Tokenglass learns what 1% costs you. When your pace would fill the limit before it resets, the panel says when, and a notification tells you once per window. Turn it off from the gear menu

## [0.7] — 2026-12-02

- **Your profile**: the Rhythm window now gives your hours a name, like Double Shift or Night Owl. There are 24, and the ⓘ next to it tells you why you got yours. It takes 14 days of history
- The Rhythm window shows the last 4 weeks, hour by hour, with your usual hours and the average for each day
- Below it, the last 7 days against the 7 before, your longest stretch, and how much was late at night
- The Month window has the same wheel as Week: drag, scroll, click a month or use the arrow keys
- The project, day or session you pick in a window stays picked when you switch pages
- Fixed: the Why window now counts subagent steps in a session, like Month and the cost already did
- "Input + cache write" is now just "Input" everywhere
- Uses less CPU in the background: the panel and the window are no longer redrawn while hidden

## [0.6] — 2026-12-01

- **Export and import your history**: back up your usage history to a file, or move it to a new Mac. Importing adds to the history already there, and nothing is counted twice. Both are in the gear menu

## [0.5] — 2026-12-01

- **Other computers**: Today and Week show how much ran on each computer you use over SSH from the Claude desktop app. These sessions were already counted. Thanks to tberk
- The panel tells you more clearly when an update is available, and links to the release notes after you update
- With Neon Coast, the label in the menu bar shows a cocktail glass
- Project names are right for Linux home folders (`/home/…`)

## [0.4] — 2026-12-01

- New tab: **Month**. A calendar of the month, brighter on busier days, with your projects and which models the cost went to. Use the arrows to see earlier months
- **See the days** opens the calendar in the window. Pick a day to see the projects and sessions you worked on
- The difference from the month before is shown only when both months were recorded from the first day

## [0.3] — 2026-12-01

- **More complete numbers**: Claude Code makes some calls it does not log step by step. Tokenglass now adds them from Claude Code's own session totals, including for past days whose logs are still on your Mac. Your totals may go up, and a session that is still open can read low until it closes
- **Tips**: hover a number for its details, or an "i" for what it means
- **Menu Bar** setting: show tokens and cost, tokens only or cost only. Thanks to tberk
- The Why window lists sessions by title
- Project names are right for more folders, such as `~/projects`, `~/work`, iCloud Drive and external disks
- A `+` after the cost in the menu bar means some usage has no known price
- The panel scrolls when it is taller than the screen
- Much less background CPU use

## [0.2] — 2026-12-01

- New theme: **Neon Coast**, a neon sunset by the sea. Click the gear and choose **Theme**
- With Neon Coast, the menu bar shows your usage in its own label, readable on any wallpaper
- The default look is unchanged

## [0.1.1] — 2026-12-01

- No changes to the app. This release checks that automatic updates work
- Tokenglass can now also be installed with Homebrew

## [0.1] — 2026-12-01

First release: your Claude Code usage in the macOS menu bar.

- **Today**: tokens and estimated cost, compared with your usual day, by project
- **Week**: this week against last week
- **Rhythm**: the hours you use Claude Code
- **Why**: what the cost went to
