// Use only a single key supplied by the university's registration servlet.
// The connector never derives a key or passes one to the shared agenda.
export function registrationKey(url: URL) {
  const keys = url.searchParams.getAll("_flowExecutionKey");
  return keys.length === 1 && keys[0].length <= 256 &&
    /^(?:e\d+s\d+|_c[\w-]+_k[\w-]+)$/.test(keys[0]) ? keys[0] : null;
}
