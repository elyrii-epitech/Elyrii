# Elyrii server API reference

This reference is generated from the server code with TypeDoc. It covers the nine modules,
the database access layer and the shared code.

| Module | Route | Role |
|---|---|---|
| `auth` | `/auth` | Registration, sign-in, email verification, password reset |
| `user` | `/user` | Profile, mood, settings, mascot, Home activities, export, account deletion |
| `chat` | `/chat` | WebSocket, conversations and history |
| `journal` | `/journal` | Notes, tags and media |
| `quest` | `/challenge` | Challenges, AI suggestions and completion |
| `coach` | `/coach` | Guided programmes and their steps |
| `meditation` | `/meditation` | Catalog and sessions |
| `notification` | `/notifications` | In-app notifications |
| `context` | `/context` | Facts, memories and summaries, and what the user can correct or forget |

## Try the routes

Start the server, then open `http://localhost:3000/swagger`. The same description is
available as JSON at `/openapi.json`. Some routes, such as `/user` and `/context`, are not
described there yet.

## Generate this reference

```bash
cd elyrii_server && bun install && bun run docs:build
```

The files go to `elyrii_server/docs/api/`, which is not committed. Write JSDoc comments in
the code to describe your functions: they appear here.
