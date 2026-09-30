// The server's API: JSON both ways, the session in its cookie. An error
// carries the server's sentence for a person.
export async function api(method, path, body) {
  const res = await fetch(`/api${path}`, {
    method,
    headers: body === undefined ? {} : { 'Content-Type': 'application/json' },
    body: body === undefined ? undefined : JSON.stringify(body),
    credentials: 'same-origin',
  });
  const data = await res.json().catch(() => ({}));
  if (!res.ok) {
    const error = new Error(data.error || `The server answered ${res.status}.`);
    error.status = res.status;
    error.data = data;
    throw error;
  }
  return data;
}
