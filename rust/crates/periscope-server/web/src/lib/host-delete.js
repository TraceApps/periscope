// What wakes through a saved host (its Wake Through): your saved hosts and
// computers, by name, for Delete's question to say before it's gone (the
// app's host_delete.dart; the server's hosts have no jump hosts, so only
// the wake half is here). A host is chosen as Wake Through by its client id.
export function wakingThrough(host, hosts = [], devices = []) {
  if (!host?.client) return [];
  return [
    ...hosts.filter((x) => x.mine && x.id !== host.id && x.options?.wake_via === host.client).map((x) => x.label),
    ...devices.filter((d) => d.wake_via === host.client).map((d) => d.name),
  ];
}
