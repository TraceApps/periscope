// How hard a password is to guess, as NoteTrace's meter and the server's
// Strong policy judge it (zxcvbn: 0 to 4). Its dictionaries are large, so
// they're loaded the first time someone types a password, not with the page.

let checker = null;

async function load() {
  if (!checker) {
    checker = (async () => {
      const [{ ZxcvbnFactory }, common, en] = await Promise.all([
        import('@zxcvbn-ts/core'),
        import('@zxcvbn-ts/language-common'),
        import('@zxcvbn-ts/language-en'),
      ]);
      return new ZxcvbnFactory({
        translations: en.translations,
        graphs: common.adjacencyGraphs,
        dictionary: { ...common.dictionary, ...en.dictionary },
      });
    })();
  }
  return checker;
}

/** { score, warning, suggestions } for [password], worse if it echoes [mine]. */
export async function estimate(password, mine = []) {
  if (!password) return { score: 0, warning: '', suggestions: [] };
  // Each word of a name on its own, as the server checks it.
  const words = mine
    .filter(Boolean)
    .flatMap((m) => String(m).toLowerCase().split(/[^\p{L}\p{N}]+/u))
    .filter((w) => w.length >= 3);
  const result = (await load()).check(password, words);
  return { score: result.score, warning: result.feedback.warning ?? '', suggestions: result.feedback.suggestions ?? [] };
}

export const LABELS = ['Very weak', 'Weak', 'Fair', 'Strong', 'Very strong'];

/** What a Strong policy asks for (the server's STRONG_SCORE). */
export const STRONG = 3;
