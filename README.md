# Emberfall Idle

A fantasy idle RPG with dungeons, raids, quests, trainable skills, chat, guilds and highscores.

**Play:** https://sinmarda.github.io/Emberfall-Idle/

## How it is built

Plain HTML, CSS and JavaScript. No framework, package manager or build step.
The only file reference is the relative `config.js`, so no base path setting is needed.
Fonts load from Google Fonts, with a fallback if they are unavailable.

| File | Purpose |
|---|---|
| `index.html` | The whole game |
| `config.js` | Public connection settings for online features |
| `supabase/schema.sql` | Database setup for chat, guilds and highscores |
| `.github/workflows/pages.yml` | Publishes the game on every push to `main` |

To run it on your computer, open `index.html` in a browser.

## Publish

1. The repository must be **Public** (on a free GitHub account).
2. **Settings > Pages > Build and deployment > Source: GitHub Actions**.
3. Push to `main`, or run **Actions > Deploy to GitHub Pages > Run workflow**.

## Online features (optional)

Anyone with the link can play. Chat, guilds and highscores also need a free [Supabase](https://supabase.com) project and an invite code that you choose.

1. Create a Supabase project.
2. In **SQL Editor**, paste `supabase/schema.sql`. In the editor only, replace `CHANGE-ME-please` with a long invite code, then **Run**. Joining stays closed until you do.
3. Under **Authentication**, enable **anonymous sign-ins**.
4. Put the **Project URL** and **publishable** (or **anon public**) key in `config.js`, then commit and push.
5. Share the invite code privately with players who should have online access.

### Keys and safety

- The publishable/anon key is designed to be visible in a web page. The database rules in `schema.sql` control what it can do.
- **Never** commit the `service_role` or secret key, your database password, or your real invite code.
- Scores are reported by each player's browser and can be faked. Treat highscores as friendly rankings.
- If you publish the invite code openly, anyone can chat. You are then responsible for moderating (delete rows in **Table Editor > messages**, remove users under **Authentication > Users**).

## Saves

Heroes are saved in the player's browser. Use **Legacy > Copy save code** to back up or move one.
Online identity is separate and tied to the browser.
