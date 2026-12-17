# SixM resource template

A starting point for your own [SixM](https://sixm.win) resources: one working resource with tests,
VS Code completion for the whole `msix.*` API, and a GitHub Actions check that runs the tests on
every push. No game, account or database is needed to develop and test.

## Use it

1. Select **Use this template** > **Create a new repository** (or download it as a ZIP).
2. Clone your new repository, then clone the SDK into it as `.sdk` (it is in `.gitignore`):

   ```sh
   git clone https://github.com/YOU/your-resources
   cd your-resources
   git clone https://github.com/PlaySixM/sdk .sdk
   ```

3. Open the folder in VS Code and install the recommended **Lua** extension (sumneko). Hover
   `msix.store.incr` in `resources/acme.greeter/main.lua`: you should see its arguments, permission
   and errors.
4. Rename `acme.greeter` (the folder and the `id` in `resource.toml`) and start changing it.
5. Delete the files that belong to this template repository, not to yours: in `.github/`,
   `CLA.md`, `CODEOWNERS`, `CONTRIBUTING.md`, `SECURITY.md`, `TRADEMARK.md`,
   `PULL_REQUEST_TEMPLATE.md`, `ISSUE_TEMPLATE/` and `workflows/cla.yml`. Keep
   `workflows/test.yml`.

## What is in here

| Path | What it is |
|---|---|
| `resources/acme.greeter/resource.toml` | The manifest: id, scripts, config and the permissions the resource asks for |
| `resources/acme.greeter/main.lua` | A welcome message on joining, a visit counter in the store, and the `/visits` player command |
| `resources/acme.greeter/config.toml` | Settings a server owner can change without editing code (`msix.config`) |
| `resources/acme.greeter/test.lua` | Offline tests against a fake server |
| `gameplay.toml` | The grants and player commands a server needs for these resources |
| `.luarc.json` | Editor settings: Lua 5.4, the SDK annotations from `.sdk/lua`, and no `io`/`debug`/`package` (a server does not have them) |
| `.github/workflows/test.yml` | Runs every `test.lua` with Lua 5.4 on each push and pull request |

Add more resources as more folders under `resources/`. The check runs all of them.

Writing for a SixM Online server? From SDK 0.2.42 the editor also completes the exports of the
online resources that ship with the server (`.sdk/lua/sixm_online.lua`), called with
`msix.resources.call`. For example, a resource that starts its own activity asks
`msix.resources.call("online.activities", "activity_of", character_id)` first and leaves a player
who is already in a race or mission alone. List `online.activities` under `[dependencies]` and ask
the server owner to add your resource to its `type_resources`.

## Test

With the SixM server package ([download](https://github.com/PlaySixM/server/releases)), no Lua install needed:

```sh
sixm-server --test-resource resources/acme.greeter     # run its test.lua
sixm-server --check-resources resources                # manifests, dependencies, syntax and grants
```

Or with Lua 5.4, the way the GitHub check does it:

```sh
lua5.4 .sdk/lua/sixm_test.lua resources/acme.greeter
```

## Run it on a server

1. Copy `resources/acme.greeter` into your server's `sixm-data/resources/`.
2. Merge `gameplay.toml` from this repository into the server's `sixm-data/gameplay.toml` and
   restart the server (grants are read at start).
3. In the server console: `resource refresh`, then `resource ensure acme.greeter`.
   `resource watch on` restarts it every time you save a file.

No server yet? [A server to develop on](https://github.com/PlaySixM/docs/blob/main/developers/host-your-server.md)
sets one up on your own PC in a few minutes.

## Learn more

- [Create your first resource](https://github.com/PlaySixM/docs/blob/main/developers/first-resource.md)
- [The scripting manual](https://github.com/PlaySixM/docs/blob/main/developers/README.md) and
  [the reference](https://github.com/PlaySixM/docs/blob/main/reference/README.md)
- [The cookbook](https://github.com/PlaySixM/docs/blob/main/cookbook/README.md): complete recipes with tests
- [Testing](https://github.com/PlaySixM/docs/blob/main/developers/testing.md) and
  [packaging and sharing](https://github.com/PlaySixM/docs/blob/main/developers/packaging.md)
- Questions: [Q&A](https://github.com/PlaySixM/docs/discussions/categories/q-a) or the
  [Discord](https://discord.gg/playsixm)

## Licence

[MIT](LICENSE): copy, change and publish your resources from this template as you like, under any licence. Calling them "for SixM" is fine; naming a product "SixM" is not ([name and logo policy](.github/TRADEMARK.md)). Contributions to the template itself follow [.github/CONTRIBUTING.md](.github/CONTRIBUTING.md).
