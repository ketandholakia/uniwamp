# BR06 Credential Flow

## Trace from creation to consumption

| Credential | Created | Stored | Path to consumer | Status |
|---|---|---|---|---|
| Generated database password | `ScriptEngine.RunStep` (`create_database_user`) via `GenerateRandomPassword(24)` | MariaDB user created through the existing protected defaults-extra-file; never written to project config by the engine | `wp config create` receives it through stdin via `credentialPrompt: dbpass` | Arguments removed; stdin channel implemented, native run unverified |
| Generated WordPress/WooCommerce DB password | as above | same | `--dbpass --prompt=dbpass` + `Session.SendLine(FDbPassword)` then `CloseInput` | Implemented; WP-CLI prompt behaviour native-unverified |
| Generated admin password | `ScriptEngine.RunStep` (`create_database_user`) via `GenerateRandomPassword(16)` | In-memory `FAdminPassword`, registered in `TSecretRegistry` | `TakeAdminCredential` returns `TAdminCredentialHandoff` to the script manager form | Masked field in UI with explicit Reveal/Hide and Copy buttons; cleared on close; native UI exercise unverified |
| WordPress/WooCommerce admin password | generated internally by `wp core install` | not captured by UniWamp | printed once by WP-CLI, then redacted by diagnostics | Reset path documented in post-install notes (`wp user update admin --prompt=user_pass`) |
| Akaunting admin/DB passwords | manual, chosen by operator in terminal | project `.env` written by operator | manual `php artisan install` | Recipe disabled with reason |
| OpenCart admin/DB passwords | manual, chosen by operator in web installer | `config.php` written by installer | browser installer | Recipe disabled with reason |

## Rules enforced

- `TScriptEngine.ValidateStepCredentialPolicy` refuses any `run` step whose arguments contain
  `${dbPassword}`, `${adminPassword}`, `${rootPassword}`, `${password}`, `${pass64}`,
  `${secret}`, `${token}` or `${apikey}`. The same check therefore runs during both preflight
  (`ValidateRequirements`) and execution (`RunStep`).
- `credentialPrompt` accepts only `dbpass` or `adminpass`; any other value is refused.
- Generated credentials are registered in `TSecretRegistry` so any accidental appearance in
  streamed output, logs or exception messages is replaced with `[redacted]`.
- On failed execution, registered generated secrets are forgotten and `FAdminPassword` is cleared.

## Administrator credential panel

`Ui.UniWamp.ScriptManagerForm` shows a dedicated credential panel after a successful install when
`TAdminCredentialHandoff.IsSet` is true:

- The read-only field displays only masked text by default (`TAdminCredentialHandoff.MaskedText`).
- `Reveal` requires an explicit click and shows the value; the button then reads `Hide` and
  returns the field to masked text.
- `Copy` requires an explicit click; it reveals the value, copies it to the clipboard, then
  re-masks the field. Nothing populates the clipboard automatically.
- The caption instructs the operator to save the credential before closing and states it is not
  stored and cannot be recovered afterwards.
- On form destroy, the field text is cleared and `TAdminCredentialHandoff.Clear` removes the
  secret from the registry.

## Operator guidance

- Akaunting: copy `.env.example` to `.env`, fill the generated database name/user, run
  `php artisan install` yourself and enter the admin credentials interactively.
- OpenCart: open the web installer in the browser and choose your own credentials.
- WordPress/WooCommerce: if the one-time admin password line was lost, run
  `wp-cli.phar user update admin --prompt=user_pass` in the project directory.

## Known limitations

- Live UI exercise of the reveal/copy panel and WP-CLI stdin prompt are deferred to native
  qualification (NQ-31, NQ-33).
- The DB password is not offered for manual flows (Akaunting/OpenCart) because those recipes
  are disabled rather than attempting to hand a database credential to a manual installer.
