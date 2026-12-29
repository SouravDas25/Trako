# External login (OAuth 2.1 / OIDC)

Trako can accept access tokens from a separate auth server, next to its own password login. With none of
the settings below, only password login exists.

An external token is accepted when its signature, issuer, expiry and audience are right. Its issuer and subject
decide which Trako user it belongs to.

## First login

At the first login there is no link between the subject and a Trako user yet. Trako then asks the auth server's
userinfo endpoint for the email address:

| Email address | Result |
|---|---|
| Verified, and one Trako user has it | That user is linked |
| Verified, and no Trako user has it | A new user is created and linked |
| Not verified, or missing | Refused with 401 |
| The Trako user is already linked to another login | Refused with 401 |

The email address is not used again after that, so changing it on either side does not change who is logged in.

**Everyone who can get a token for Trako gets an account.** The members of the client's tenant decide who that is.

Users cannot change their own email address in Trako while an external issuer is configured. Otherwise someone could
enter another person's address and receive that person's first login. New users have no phone number or password, so
they can only log in through the auth server.

## Settings

| Environment variable | Default | Meaning |
|---|---|---|
| `LOCAL_LOGIN_ENABLED` | `true` | Trako's own password login. `false` makes `/api/login` and `/api/oauth/token` return 404 and rejects tokens that Trako issued. |
| `AUTH_EXTERNAL_ISSUER` | empty | Exact issuer of the auth server, for example `https://auth.example.com/tenant.example.com`. Setting it turns external login on. |
| `AUTH_EXTERNAL_AUDIENCE` | empty | Value that must be in the token's `aud`. Required with an issuer. |
| `AUTH_EXTERNAL_CLIENT_ID` | empty | Client id that the Trako app uses. Required with an issuer. |
| `AUTH_EXTERNAL_SCOPES` | `openid email profile offline_access` | Scopes that the Trako app requests, separated by spaces. |
| `AUTH_EXTERNAL_JWKS_CACHE_TTL` | `1h` | How long the auth server's signing keys are cached. |

Trako refuses to start when an issuer is set without an audience or client id, or when password login is
off and there is no issuer.

`GET /api/auth/config` is public and tells the app which logins are available.

## Register Trako on the auth server

Create the client with `POST /api/clients/create`. The admin UI has no field for `allowedResources`.

- `isPublic`: `true`, and `requirePkce`: `true`.
- `allowedScopes`: list every scope in `AUTH_EXTERNAL_SCOPES`. An empty value breaks login.
  Without `email`, first logins are refused.
- `allowedResources`: exactly the `AUTH_EXTERNAL_AUDIENCE` value, for example `https://trako.example.com/api`.
- Redirect URIs: the ones listed in `frontend/README.md` for the platforms you use. They must match exactly,
  including the port. The allowed CORS origins are derived from them. The CLI uses the one for Windows and Linux.

`allowedScopes` and `allowedResources` cannot be changed afterwards, so check them before you create the client.

Also note:

- **Issuer:** use the tenant's domain in `AUTH_EXTERNAL_ISSUER`, not an alias. It has to equal the `issuer` in
  `<issuer>/.well-known/openid-configuration`.
- **Audience:** use the resource value, never the audience that the server shares between all applications.
  It must also differ from the client id, because ID tokens carry the client id as their audience.
- **Client id:** use the UUID, not an alias. With an alias, token calls from the web app fail CORS.
- **Algorithm:** keep the tenant on RS256 or ES256. Restart Trako after switching between them, because the
  accepted algorithms are read once. Normal key rotation needs no restart.
- **Redirect support:** custom-scheme and `http://localhost` redirect URIs need a recent version of the auth server.
- **Membership:** every Trako user must be a member of, or subscribed to, the client's tenant.
- **Logout on web:** logging out also revokes the refresh token, at `revoke` next to the token endpoint. The web app
  can only do that if the auth server answers CORS preflight requests there. Otherwise the refresh token stays valid
  until it expires. Mobile and desktop are not affected.

## Link a user by hand

This is only needed when the first login cannot do it, for example because the email addresses differ. It needs an
admin account (`is_admin = 1` in the `users` table).

1. Find the user's subject: it is the user's id on the auth server. A refused first login also shows it in the Trako
   log, as `subject=...`. If the first login created a new user instead, delete that user's row from
   `user_identities` first.

2. Get an admin token, and find the user's id:

   ```bash
   curl -X POST https://trako.example.com/api/login \
     -H 'Content-Type: application/json' \
     -d '{"username": "<admin phone or email>", "password": "<password>"}'

   curl https://trako.example.com/api/user -H 'Authorization: Bearer <admin token>'
   ```

3. Link them:

   ```bash
   curl -X POST https://trako.example.com/api/user/<user id>/identities \
     -H 'Authorization: Bearer <admin token>' \
     -H 'Content-Type: application/json' \
     -d '{"subject": "<subject from the log>"}'
   ```

| Response | Meaning |
|---|---|
| 200 | Linked, or it was already linked to this user |
| 400 | No issuer is configured, or the subject is blank or longer than 255 characters |
| 401 | You are not an admin |
| 404 | There is no such Trako user |
| 409 | The subject is linked to a different user |

**Never link the subject `oauth`.** The auth server uses it for every machine token (client credentials), so any
such token would be logged in as that user.

There is no endpoint for removing a link. Delete the row from `user_identities` instead.

## Turn password login off

Set `LOCAL_LOGIN_ENABLED=false` and restart, once every user is linked and has logged in through the auth server.
The Trako CLI then needs `trako auth login --sso`, which also works without a browser (see `cli/README.md`).

## When the auth server is down

People who are logged in keep working until their access token expires, as long as Trako has the signing keys
cached. New logins fail, and after a restart Trako rejects all external tokens until it can fetch the keys.

To let people in with their Trako password:

1. Set `LOCAL_LOGIN_ENABLED=true` and restart Trako.
2. Log in with phone number or email and password.
3. When the auth server is back, set it to `false` again and restart. Tokens from step 2 stop working.

This only helps users who know their Trako password, so keep at least the admin password somewhere safe.
