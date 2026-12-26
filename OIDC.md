# Sign-in clients

hob can give an app sign-in through the household's OIDC provider
([Pocket ID](https://pocket-id.org)) without anyone opening the provider's
admin pages. It makes the client, sets the issuer, client id, and secret on
the app in Coolify, and restarts the app. The secret goes from the provider
to the app; no person or agent is shown it. It is what `hob:provision` does
for hob's own keys, for somebody else's.

| capability | kind | what it does |
|---|---|---|
| `oidc.clients` | read | the clients: callbacks, who may sign in, how many secrets; and the groups there are |
| `oidc.client.provision` | act | make a client, or with `update: true` change one, and hand it to its app; only a person approves |
| `oidc.client.rotate` | act | give an app a new secret, then delete the client's older ones; only a person approves |

All three are `personal`. `OidcClients` does the work and `OidcClients::PocketId`
speaks to the provider.

```json
{ "client": "parlour", "app": "parlour", "env_prefix": "PARLOUR_OIDC",
  "callbacks": ["https://parlour.example/auth/oidc/callback"], "groups": ["family"] }
```

sets `PARLOUR_OIDC_ISSUER`, `PARLOUR_OIDC_CLIENT_ID`, and
`PARLOUR_OIDC_CLIENT_SECRET` on the Coolify app named `parlour`. The app has
to read those names.

## What keeps it narrow

The provider's key can do anything there, including to people and groups, and
can't be limited. So hob is where the limits are:

- **A person approves every write**, whatever the rules say (`requires_person`,
  SENTINEL.md), and sees who may sign in, where sign-ins are sent, and which
  app gets the secret. A person's own MCP endpoint (`/v1/mcp`) runs what it is
  asked without that step, so the two writes are not offered there: ask with
  an agent's key (`/v1/sentinel/mcp`). `oidc.clients` is on both.
- **hob's own client is refused** (`HOB_OIDC_CLIENT_ID`), and so are variables
  starting `HOB_`. `/admin` signs in through it, so a bad edit would lock out
  the person who could undo it.
- **Nothing touches people or groups.** A client can only be limited to a group
  that exists. Nothing deletes a client either. Both are done at the provider.
- **Who may sign in is always said**: `groups`, or `everyone: true`. A client
  limited to groups is restricted from the moment it exists.
- **Callbacks are exact**: https, or http for localhost, and no wildcards.

These hold against an agent, not against someone who has taken over hob
itself: they would hold the key.

## When it fails part way

Everything is checked before anything is written. If Coolify then refuses the
variables, the new secret is deleted and the client stays; ask again with
`update: true` and the app is given a fresh one. An app that already holds the
client's secret keeps it. If the app has the variables but a dead secret, or
the restart failed, `oidc.client.rotate` puts it right.

## Setting it up

| var | on | value |
|---|---|---|
| `STATIC_API_KEY` | Pocket ID | a long random string: turns on its admin API key |
| `POCKET_ID_API_KEY` | hob | the same string |
| `POCKET_ID_URL` | hob | optional; `HOB_OIDC_ISSUER` when not set |

`COOLIFY_URL` and `COOLIFY_TOKEN` are the ones `hob:provision` uses. hob-jobs
doesn't need the key: what a person approves runs in hob. To revoke it, take
`STATIC_API_KEY` off Pocket ID and redeploy.

The paths are Pocket ID v2's. v3 moves its admin API to `/api/admin`, so
`OidcClients::PocketId` changes when the provider is upgraded.
