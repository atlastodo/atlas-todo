// SY-P: WebAuthn for the Flutter web build. Options and credentials cross as WebAuthn JSON strings
// (base64url for binary); the PRF output comes back separately, base64url, when the passkey gave
// one. Errors are rethrown with a `name` the app maps: NotAllowedError (dismissed or none found).
(function () {
  const b64u = {
    enc(buf) {
      const b = new Uint8Array(buf instanceof ArrayBuffer ? buf : buf.buffer.slice(buf.byteOffset, buf.byteOffset + buf.byteLength));
      let s = "";
      for (const x of b) s += String.fromCharCode(x);
      return btoa(s).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
    },
    dec(text) {
      const t = text.replace(/-/g, "+").replace(/_/g, "/");
      const s = atob(t + "===".slice((t.length + 3) % 4));
      const b = new Uint8Array(s.length);
      for (let i = 0; i < s.length; i++) b[i] = s.charCodeAt(i);
      return b;
    },
  };

  function prfInputs(prf) {
    if (!prf) return undefined;
    const out = {};
    if (prf.eval) out.eval = { first: b64u.dec(prf.eval.first) };
    if (prf.evalByCredential) {
      out.evalByCredential = {};
      for (const [id, v] of Object.entries(prf.evalByCredential)) out.evalByCredential[id] = { first: b64u.dec(v.first) };
    }
    return out;
  }

  function creationOptions(o) {
    if (PublicKeyCredential.parseCreationOptionsFromJSON) {
      const { extensions, ...rest } = o;
      const parsed = PublicKeyCredential.parseCreationOptionsFromJSON(rest);
      if (extensions) parsed.extensions = { ...extensions, prf: prfInputs(extensions.prf) };
      return parsed;
    }
    return {
      ...o,
      challenge: b64u.dec(o.challenge),
      user: { ...o.user, id: b64u.dec(o.user.id) },
      excludeCredentials: (o.excludeCredentials || []).map((c) => ({ ...c, id: b64u.dec(c.id) })),
      extensions: o.extensions ? { ...o.extensions, prf: prfInputs(o.extensions.prf) } : undefined,
    };
  }

  function requestOptions(o) {
    if (PublicKeyCredential.parseRequestOptionsFromJSON) {
      const { extensions, ...rest } = o;
      const parsed = PublicKeyCredential.parseRequestOptionsFromJSON(rest);
      if (extensions) parsed.extensions = { ...extensions, prf: prfInputs(extensions.prf) };
      return parsed;
    }
    return {
      ...o,
      challenge: b64u.dec(o.challenge),
      allowCredentials: (o.allowCredentials || []).map((c) => ({ ...c, id: b64u.dec(c.id) })),
      extensions: o.extensions ? { ...o.extensions, prf: prfInputs(o.extensions.prf) } : undefined,
    };
  }

  function extensionResults(cred) {
    const ext = cred.getClientExtensionResults() || {};
    const out = {};
    if (ext.credProps) out.credProps = ext.credProps;
    let prfOutput = null;
    if (ext.prf) {
      if (ext.prf.enabled !== undefined) out.prf = { enabled: ext.prf.enabled };
      const first = ext.prf.results && ext.prf.results.first;
      if (first) prfOutput = b64u.enc(first);
    }
    return { out, prfOutput };
  }

  function json(cred, registration) {
    const r = cred.response;
    const { out, prfOutput } = extensionResults(cred);
    const response = registration
      ? {
          clientDataJSON: b64u.enc(r.clientDataJSON),
          attestationObject: b64u.enc(r.attestationObject),
          transports: r.getTransports ? r.getTransports() : [],
        }
      : {
          clientDataJSON: b64u.enc(r.clientDataJSON),
          authenticatorData: b64u.enc(r.authenticatorData),
          signature: b64u.enc(r.signature),
          userHandle: r.userHandle ? b64u.enc(r.userHandle) : null,
        };
    return JSON.stringify({
      credential: {
        id: cred.id,
        rawId: b64u.enc(cred.rawId),
        type: cred.type,
        response,
        authenticatorAttachment: cred.authenticatorAttachment || null,
        clientExtensionResults: out,
      },
      prfOutput,
    });
  }

  window.atlasPasskeys = {
    supported() {
      return !!(window.PublicKeyCredential && navigator.credentials);
    },
    async create(optionsJson) {
      const cred = await navigator.credentials.create({ publicKey: creationOptions(JSON.parse(optionsJson)) });
      return json(cred, true);
    },
    async get(optionsJson) {
      const cred = await navigator.credentials.get({ publicKey: requestOptions(JSON.parse(optionsJson)) });
      if (!cred) throw Object.assign(new Error("no passkey"), { name: "NotAllowedError" });
      return json(cred, false);
    },
  };
})();
