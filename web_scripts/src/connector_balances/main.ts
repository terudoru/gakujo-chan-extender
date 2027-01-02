import { liveView, names, normalized, origin, staticView, type View } from "../shared/academic_inquiry.js";
import { registrationKey } from "../shared/registration_inquiry.js";
import { readTable, type Balances } from "./table.js";

declare const __mbgConfig: { attempt: string; categoryPattern: string };
type Bridge = { take(owner: string): string | null; cancel(owner?: string): void };
const host = window as Window & { __mbgConnectorBalances?: Bridge };
const registrationFlow = "RSW0001000-flow";
const registration = origin + "/campusweb/campussquare.do?_flowId=" + registrationFlow;
const servletPath = /^\/campusweb\/campussquare\.do(?:;jsessionid=[\w.-]+)?$/;
const localePattern = /^[a-z]{2}([_-][A-Z]{2})?$/;
const login = 'input[type="password"],input[name="ninshoCode"]';
const official = /^\/campusweb\/(?:campusportal|campussquare|campussmart)\.do(?:;jsessionid=[\w.-]+)?$/;
const expired = new Error();
const allowed = new RegExp(__mbgConfig.categoryPattern);

function portal(url: URL) {
  return url.origin === origin && !url.username && !url.password && official.test(url.pathname);
}

// A Spring registration flow can replace the flow ID with an execution key.
// Reject any other parameter (including events) before reading the response.
function registrationResponse(url: URL) {
  const p = url.searchParams;
  return portal(url) && servletPath.test(url.pathname) && !url.hash &&
    (p.has("_flowId") || p.has("_flowExecutionKey")) &&
    Array.from(p.keys()).every(k =>
      /^(?:_flowId|_flowExecutionKey|locale)$/.test(k) && p.getAll(k).length === 1) &&
    (!p.has("_flowId") || p.get("_flowId") === registrationFlow) &&
    (!p.has("_flowExecutionKey") || !!registrationKey(url)) &&
    (!p.has("locale") || localePattern.test(p.get("locale")!));
}

function displayed(doc: Document, docs: Document[], depth = 0) {
  if (!portal(new URL(doc.URL))) return;
  if (docs.length >= 20 || doc.querySelector(login)) throw expired;
  docs.push(doc);
  if (depth >= 4) return;
  for (const frame of Array.from(doc.querySelectorAll<HTMLIFrameElement>("iframe,frame"))) {
    if (liveView.visible(frame) && frame.contentDocument) displayed(frame.contentDocument, docs, depth + 1);
  }
}

// Reconstruct the known registration menu GET. Never replay menu scripts,
// execution keys, events, semester tabs, student or grade inquiry URLs.
function menu(docs: Document[]) {
  for (const doc of docs) {
    for (const link of Array.from(doc.querySelectorAll("a[href]"))) {
      if (normalized(link.textContent).replace(/\s/g, "") !== names.registration) continue;
      try {
        const url = new URL(link.getAttribute("href")!, doc.URL);
        const locale = url.searchParams.get("locale");
        url.searchParams.delete("locale");
        if (url.href === registration && locale && localePattern.test(locale))
          return registration + "&locale=" + locale;
      } catch { /* Use the canonical flow. */ }
    }
  }
  return registration;
}

// A form is never submitted. Only reconstruct the report action from a
// newly fetched inquiry; the visible page's flow belongs to the student.
type Report = { url: string; key?: string };
const outputButton = 'input[type="submit"][value="履修科目確認表"]';

function outputReport(doc: Document, href: string, view: View): Report | undefined {
  const key = registrationKey(new URL(href));
  // Other forms can share the id. Identify the report by its name and its
  // unique, form-local submit button, never by getElementById.
  const forms = doc.querySelectorAll('form[name="OutputPdfForm"]');
  if (!key || forms.length !== 1 || doc.querySelectorAll(outputButton).length !== 1) return;
  const form = forms[0];
  const action = form.getAttribute("action");
  if (!action || form.id !== "rishuReferForm" ||
      form.getAttribute("method")?.toLowerCase() !== "post" || form.hasAttribute("onsubmit") ||
      form.querySelector("[form],[formaction],[formmethod],[formenctype],[formtarget],[onclick],:disabled,[disabled]") ||
      doc.querySelector('[form="rishuReferForm"]')) return;
  const url = origin + "/campusweb/campussquare.do";
  if (new URL(action, href).href !== url) return;
  const fields = form.querySelectorAll("input,button,textarea,select,object");
  const button = form.querySelector(outputButton);
  if (fields.length !== 3 || !button || button.getAttribute("name") || !view.visible(button)) return;
  const hidden = (name: string) =>
    form.querySelector('input[type="hidden"][name="' + name + '"]')?.getAttribute("value");
  if (hidden("_flowExecutionKey") !== key || hidden("_eventId") !== "outputPdf") return;
  return { url, key };
}

function canRequestReport(docs: Document[]) {
  return docs.every(doc => {
    if (doc.querySelector(login + ',form#enqueteAnsewerInputForm,#gakuComment,textarea:not([disabled]),' +
      'input[type="file"],[contenteditable="true"],form[id*="rishu" i],form[name*="rishu" i],' +
      'a[onclick*="CallDetail("],a[href*="_eventId=add"]')) return false;
    if (new URL(doc.URL).searchParams.get("_flowId") === registrationFlow) return false;
    for (const frame of Array.from(doc.querySelectorAll<HTMLIFrameElement>("iframe,frame"))) {
      if (liveView.visible(frame) && (!frame.contentDocument || !docs.includes(frame.contentDocument))) return false;
    }
    return true;
  });
}

function report(doc: Document, href: string, view: View, fresh: boolean): Report | undefined {
  const urls = new Set<string>();
  for (const link of Array.from(doc.querySelectorAll("a[href]"))) {
    if (!view.visible(link)) continue;
    const labels = [link.textContent, link.getAttribute("title"), link.getAttribute("aria-label"),
      ...Array.from(link.querySelectorAll("img[alt]"), image => image.getAttribute("alt"))];
    if (!labels.some(text => normalized(text).replace(/\s/g, "") === names.balances)) continue;
    try {
      const url = new URL(link.getAttribute("href")!, href);
      if (url.origin !== origin || url.username || url.password || url.hash) continue;
      const p = url.searchParams;
      const file = /^\/campusweb\/(?:[\w.-]+\/)*[\w.-]+\.pdf$/i.test(url.pathname) &&
        Array.from(p.keys()).every(k => /^(?:id|reportId|nendo|year|v|version)$/.test(k) &&
          p.getAll(k).length === 1 && /^\d{1,12}$/.test(p.get(k)!));
      const servlet = servletPath.test(url.pathname) &&
        link.getAttribute("type")?.toLowerCase() === "application/pdf" &&
        Array.from(p.keys()).length === 1 && !!registrationKey(url) &&
        registrationKey(url) === registrationKey(new URL(href));
      if (file || servlet) urls.add(url.href);
    } catch { /* A malformed link cannot authorize a request. */ }
  }
  if (fresh && doc.querySelector(outputButton)) {
    return urls.size ? undefined : outputReport(doc, href, view);
  }
  return urls.size === 1 ? { url: [...urls][0] } : undefined;
}

function project(doc: Document, href: string, view: View, source: "displayed" | "direct" | "redirected" = "displayed") {
  if (doc.querySelector(login)) throw expired;
  const headings = doc.querySelectorAll("h1,h2,h3,h4,caption,th:only-child,td:only-child,legend,.title,.pageTitle");
  const hasHeading = (name: string) => Array.from(headings).some(el =>
    !el.closest('nav,a,button,[role="menu"]') && !el.querySelector("a,button,th,td") &&
    view.visible(el) && normalized(view.text(el)).replace(/\s/g, "") === name);
  // A grade inquiry that the user already has open can contain a separate
  // balance table. Never derive a download URL from that inquiry.
  const flow = new URL(href).searchParams.get("_flowId");
  const grades = hasHeading(names.grades) || !!doc.querySelector(
    source === "displayed" ? "form#taniReferListForm + table" : "form#taniReferListForm");
  const marked = hasHeading(names.registration) ||
    Array.from(doc.querySelectorAll('div.tblDivNml a[onclick*="CallDetail"]')).some(el =>
      view.visible(el) && /^\s*(?:return\s+)?CallDetail\s*\(/.test(el.getAttribute("onclick")!));
  const isRegistration = !grades && (!flow || flow === registrationFlow) &&
    (marked || (source !== "redirected" && flow === registrationFlow));
  if (!isRegistration && (source !== "displayed" || (!grades && !hasHeading(names.balances)))) return null;
  const pdf = isRegistration ? report(doc, href, view, source !== "displayed") : undefined;
  const html = readTable(doc, view, allowed);
  return html || pdf ? { html, pdf } : null;
}

async function download(target: string, pdf: boolean, signal: AbortSignal, key?: string) {
  const limit = (pdf ? 2 : 4) * 1024 * 1024;
  const response = await fetch(target, {
    ...(key ? {
      method: "POST", headers: { "Content-Type": "application/x-www-form-urlencoded" },
      body: "_flowExecutionKey=" + encodeURIComponent(key) + "&_eventId=outputPdf",
    } : { method: "GET" }),
    mode: "same-origin", credentials: "same-origin",
    cache: "no-store", redirect: pdf ? "error" : "follow", signal,
  });
  if (response.status === 401 || response.status === 403 || !response.url) throw expired;
  const redirected = response.redirected || response.url !== target;
  if (pdf ? redirected : !registrationResponse(new URL(response.url))) throw expired;
  const type = response.headers.get("Content-Type")?.split(";")[0].trim().toLowerCase();
  if (response.status !== 200 || !response.body || type !== (pdf ? "application/pdf" : "text/html") ||
      Number(response.headers.get("Content-Length")) > limit) throw new Error();
  const reader = response.body.getReader();
  const decoder = new TextDecoder("utf-8", { fatal: true });
  let result = "", length = 0;
  for (;;) {
    const { done, value } = await reader.read();
    if (done) break;
    if ((length += value.length) > limit) throw new Error();
    if (pdf) {
      for (let i = 0; i < value.length; i += 16384)
        result += String.fromCharCode(...value.subarray(i, i + 16384));
    } else {
      result += decoder.decode(value, { stream: true });
    }
  }
  if (pdf && !result.startsWith("%PDF-")) throw new Error();
  return { body: pdf ? btoa(result) : result + decoder.decode(), href: response.url, redirected };
}

function start() {
  if (window !== window.top || location.origin !== origin || !official.test(location.pathname)) return null;
  host.__mbgConnectorBalances?.cancel();
  const docs: Document[] = [];
  displayed(document, docs);
  if (!docs.length) return null;
  const allowReport = canRequestReport(docs);
  const sources = docs.map(doc => project(doc, doc.URL, liveView)).filter(source => source !== null);
  if (sources.length > 1) return null;
  const { attempt } = __mbgConfig;
  let result: string | null = "pending";
  let next: (() => void) | undefined;
  let cancelled = false;
  const controller = new AbortController();
  const leave = () => cancel();
  const lifetime = setTimeout(leave, 22000);
  function cancel(owner?: string) {
    if (cancelled || (owner !== undefined && owner !== attempt)) return;
    cancelled = true;
    delete host.__mbgConnectorBalances;
    window.removeEventListener("pagehide", leave);
    clearTimeout(lifetime);
    controller.abort();
  }
  async function request(target: string | Report, fallback?: Balances | null) {
    const pdf = typeof target !== "string";
    // A transfer timeout can still leave usable HTML. Only cancellation of
    // the owning page/attempt may discard the bridge before Flutter polls it.
    const partial = () => fallback?.rows.length ? JSON.stringify({ ...fallback, complete: false }) : null;
    const timeout = setTimeout(() => {
      if (cancelled) return;
      controller.abort();
      result = partial();
    }, 8000);
    try {
      if (pdf && target.key && (!allowReport || !canRequestReport(docs))) {
        result = partial();
        return;
      }
      const { body, href, redirected } = await download(
        pdf ? target.url : target, pdf, controller.signal, pdf ? target.key : undefined,
      );
      if (controller.signal.aborted) return;
      if (pdf) {
        result = JSON.stringify({ balancePdf: body, html: fallback });
      } else {
        // No browsing context for scripts, images, forms or child frames.
        const doc = document.implementation.createHTMLDocument("");
        doc.documentElement.innerHTML = body;
        const source = project(doc, href, staticView(href), redirected ? "redirected" : "direct");
        if (source?.pdf) {
          // Wait for Flutter to recheck the account and page before requesting the report.
          const report = source.pdf;
          next = () => void request(report, source.html);
        } else result = source?.html ? JSON.stringify(source.html) : null;
      }
    } catch (error) {
      if (!controller.signal.aborted) result = error === expired ? null : partial();
    } finally {
      clearTimeout(timeout);
    }
  }
  window.addEventListener("pagehide", leave, { once: true });
  host.__mbgConnectorBalances = {
    take(owner) {
      if (cancelled || owner !== attempt) return null;
      const resume = next;
      next = undefined;
      resume?.();
      if (result !== "pending") cancel();
      return result;
    },
    cancel,
  };
  const source = sources[0];
  if (source?.pdf) void request(source.pdf, source.html);
  else if (source?.html) {
    cancel();
    return JSON.stringify(source.html);
  } else void request(menu(docs));
  return result;
}

try { __mbgEntryResult = start(); } catch { __mbgEntryResult = null; }
