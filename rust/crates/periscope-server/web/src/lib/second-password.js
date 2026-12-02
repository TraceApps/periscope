// A host that wants a key and then the account's password
// (AuthenticationMethods publickey,password): the server asks for the
// password itself, marking the question (prompts.password). The answer that
// signed in is kept in this tab's memory, as the typed sign-in is, so a
// dropped session reconnects by itself instead of stopping at the question
// each time. Never stored; gone with the tab.
export function secondPassword() {
  let kept = null;
  let tried = false;
  let pending = null;
  return {
    /** A new connection: the kept one may answer once. */
    start() { tried = false; pending = null; },
    /** The answers to give [m] (a prompts message) without asking, or null
     *  to ask the person: only the server's own password question, only
     *  once per connection (asked again, the kept one was wrong). */
    answerFor(m) {
      if (!m?.password || kept == null || tried) return null;
      tried = true;
      pending = kept;
      return [kept];
    },
    /** The person answered [m] with [answers]. */
    typed(m, answers) { if (m?.password) pending = answers?.[0] ?? null; },
    /** Signed in: what was answered is the one to keep. */
    signedIn() { if (pending != null) kept = pending; pending = null; },
    /** A new sign-in typed into the form: nothing from the last one. */
    forget() { kept = null; pending = null; },
  };
}
