// Shared XML write helpers for OOXML serialisers.
//
// Every typed model node carries an `extension : Array[@xml.XmlElement]`
// for unmodelled children; the serialisers in turn need a
// counterpart that emits those captured subtrees back to the wire
// without loss. `write_xml_element` walks the captured DOM recursively
// and feeds events into a `@xml.XmlWriter`.
//
// Namespace handling: the writer requires every namespace URI used in
// an element or attribute name to have a prefix already bound via
// `XmlWriter::bind_namespace`. The captured `XmlElement`s carry only
// resolved URIs (the reader strips `xmlns:*` declarations), so this
// helper has to allocate prefixes itself for any URI the caller hasn't
// pre-bound. We track pre-bound URIs through a caller-supplied
// `known_prefixes : Map[String, String]` (URI → prefix). Anything not
// in that map gets a fresh `ext0`, `ext1`, … prefix bound on-the-fly
// and emitted as an `xmlns:extN` attribute at the element where the
// URI first appears.
//
// Calling convention: callers bind the document's well-known
// namespaces (e.g. `p`, `a`, `r`) on the writer **and** populate
// `known_prefixes` with the same entries before invoking
// `write_xml_element`. The helper then handles only the long-tail
// foreign-namespace extensions that real-world PPTX occasionally
// carries inside `<p:extLst>` and friends.

///|
/// Mutable counter for fresh `extN` prefixes. Carried alongside the
/// known-prefix map so nested calls share the same allocator.
///
/// - `known_prefixes` — URI → prefix bindings the writer already knows.
///   Updated in place as `write_xml_element` discovers foreign URIs.
/// Next free `extN` counter.
pub struct WriteCtx {
  priv known_prefixes : Map[String, String]
  priv mut next_ext : Int32
}

///|
/// Create a fresh write context seeded with the well-known OOXML
/// namespaces bound to their canonical short prefixes (`a`, `p`, `r`).
/// Callers must also call `bind_namespace` on their writer for the same
/// URIs — this helper only tracks what the writer is *expected* to
/// know; it can't introspect the writer's actual state.
pub fn WriteCtx::with_well_known_prefixes() -> WriteCtx {
  let m : Map[String, String] = Map([])
  m[drawing_ns] = "a"
  m[presentation_ns] = "p"
  m[office_relationships_ns] = "r"
  { known_prefixes: m, next_ext: 0, }
}

///|
/// Register a namespace already bound on the associated XML writer.
pub fn WriteCtx::bind_namespace(
  self : WriteCtx,
  prefix : String,
  uri : String,
) -> Unit {
  self.known_prefixes[uri] = prefix
}

///|
/// Write a captured `XmlElement` subtree onto `w` verbatim, allocating
/// fresh prefixes (and emitting their `xmlns:extN` declarations) for
/// any namespace URI not already in `ctx.known_prefixes`. Mutates
/// `ctx` so subsequent calls reuse the allocations.
pub fn write_xml_element(
  w : @xml.XmlWriter,
  ctx : WriteCtx,
  el : @xml.XmlElement,
) -> Unit raise @xml.XmlError {
  // 1. Bind any URIs in this element's name + attribute names that
  //    aren't yet known. Track which ones were freshly bound at this
  //    level so we emit their `xmlns:extN` decls on the start tag.
  let newly_bound : Array[(String, String)] = [] // (prefix, uri)
  ensure_uri_bound(w, ctx, el.name.uri, newly_bound)
  for kv in el.attributes {
    ensure_uri_bound(w, ctx, kv.0.uri, newly_bound)
  }
  // Markup compatibility names namespace *prefixes* in attribute values:
  // `mc:Choice Requires="a14 p14"`, and `mc:Ignorable` / `mc:MustUnderstand`
  // on any element. Those prefixes must be in scope on the element. Parsing
  // keeps URIs, not prefixes, so bind each named prefix we know the URI of
  // here, under that prefix.
  let is_choice = el.name.uri == markup_compatibility_ns &&
    el.name.local_name == "Choice"
  for kv in el.attributes {
    let names_prefixes = (
        is_choice && kv.0.uri == "" && kv.0.local_name == "Requires"
      ) ||
      (
        kv.0.uri == markup_compatibility_ns &&
        (kv.0.local_name == "Ignorable" || kv.0.local_name == "MustUnderstand")
      )
    guard names_prefixes else { continue }
    for token in xml_tokens(kv.1) {
      guard well_known_uri_of_prefix(token) is Some(uri) else { continue }
      ensure_uri_bound(w, ctx, uri, newly_bound)
    }
  }
  // 2. Open the element.
  w.start_element(el.name)
  // 3. Emit xmlns declarations for the freshly-bound URIs at this
  //    element. (Already-known URIs were declared upstream.)
  for nb in newly_bound {
    w.namespace_attr(nb.0, nb.1)
  }
  // 4. Emit attributes verbatim.
  for kv in el.attributes {
    w.attribute(kv.0, kv.1)
  }
  // 5. Recurse into children, then close.
  for child in el.children {
    match child {
      Element(c) => write_xml_element(w, ctx, c)
      Text(s) => w.text(s)
      CData(s) => w.cdata(s)
    }
  }
  w.end_element()
  // 6. A foreign namespace declared here (`xmlns:extN`) only scopes to this
  //    element's subtree. Forget those bindings now so a *disjoint* sibling
  //    subtree re-declares the URI rather than emitting a prefix that is out
  //    of scope (which produces invalid XML — e.g. two media objects, each
  //    with a `<p14:media>`, on one slide). Well-known prefixes (`a`/`p`/`r`)
  //    are seeded in `ctx` and never land in `newly_bound`, so they persist.
  for nb in newly_bound {
    ctx.known_prefixes.remove(nb.1)
  }
}

///|
/// Bind `uri` on `w` with a fresh `extN` prefix iff it isn't already
/// in `ctx.known_prefixes` (and isn't the empty default-namespace
/// URI). Pushes the new (prefix, uri) onto `newly_bound` so the caller
/// can emit `xmlns:extN` on the active start tag.
fn ensure_uri_bound(
  w : @xml.XmlWriter,
  ctx : WriteCtx,
  uri : String,
  newly_bound : Array[(String, String)],
) -> Unit {
  if uri == "" {
    return
  }
  if ctx.known_prefixes.contains(uri) {
    return
  }
  // `xml:space` / `xml:lang`: the `xml` prefix is bound by definition and
  // must never be declared or rebound (Namespaces in XML 1.0 §3).
  if uri == xml_ns {
    w.bind_namespace("xml", uri)
    ctx.known_prefixes[uri] = "xml"
    return
  }
  let prefix = match well_known_prefix_of_uri(uri) {
    Some(p) if !ctx.known_prefixes.values().any(q => q == p) => p
    _ => {
      let p = "ext" + ctx.next_ext.to_string()
      ctx.next_ext = ctx.next_ext + 1
      p
    }
  }
  ctx.known_prefixes[uri] = prefix
  w.bind_namespace(prefix, uri)
  newly_bound.push((prefix, uri))
}

///|
/// UTF-8 encode a `String` into a `FixedArray[Byte]`. Mirrors
/// `bytes_to_string` (the reader-side decoder) — every serialiser
/// ends with this conversion when producing part bytes.
pub fn string_to_bytes(s : String) -> FixedArray[Byte] {
  let buf : Array[Byte] = []
  for c in s {
    let cp = c.to_int()
    if cp < 0x80 {
      buf.push(cp.to_byte())
    } else if cp < 0x800 {
      buf
      ..push((0xC0 | (cp >> 6)).to_byte())
      .push((0x80 | (cp & 0x3F)).to_byte())
    } else if cp < 0x10000 {
      buf
      ..push((0xE0 | (cp >> 12)).to_byte())
      ..push((0x80 | ((cp >> 6) & 0x3F)).to_byte())
      .push((0x80 | (cp & 0x3F)).to_byte())
    } else {
      buf
      ..push((0xF0 | (cp >> 18)).to_byte())
      ..push((0x80 | ((cp >> 12) & 0x3F)).to_byte())
      ..push((0x80 | ((cp >> 6) & 0x3F)).to_byte())
      .push((0x80 | (cp & 0x3F)).to_byte())
    }
  }
  FixedArray::makei(buf.length(), i => buf[i])
}

///|
/// The namespace of the reserved `xml` prefix.
pub let xml_ns = "http://www.w3.org/XML/1998/namespace"

///|
/// Conventional prefixes of namespaces that captured subtrees commonly
/// use. `write_xml_element` binds these URIs under their usual prefix (when
/// it is free) instead of `extN`, which keeps markup-compatibility
/// `Requires` / `Ignorable` prefix lists meaningful.
let well_known_namespace_prefixes : ReadOnlyArray[(String, String)] = [
  ("r", "http://schemas.openxmlformats.org/officeDocument/2006/relationships"),
  ("p", "http://schemas.openxmlformats.org/presentationml/2006/main"),
  ("mc", "http://schemas.openxmlformats.org/markup-compatibility/2006"),
  ("a14", "http://schemas.microsoft.com/office/drawing/2010/main"),
  ("a16", "http://schemas.microsoft.com/office/drawing/2014/main"),
  ("p14", "http://schemas.microsoft.com/office/powerpoint/2010/main"),
  ("p15", "http://schemas.microsoft.com/office/powerpoint/2012/main"),
  ("m", "http://schemas.openxmlformats.org/officeDocument/2006/math"),
  ("asvg", "http://schemas.microsoft.com/office/drawing/2016/SVG/main"),
  ("c", "http://schemas.openxmlformats.org/drawingml/2006/chart"),
  ("dgm", "http://schemas.openxmlformats.org/drawingml/2006/diagram"),
  ("p16", "http://schemas.microsoft.com/office/powerpoint/2015/main"),
  ("p159", "http://schemas.microsoft.com/office/powerpoint/2015/09/main"),
  ("a1611", "http://schemas.microsoft.com/office/drawing/2016/11/main"),
  ("aink", "http://schemas.microsoft.com/office/drawing/2016/ink"),
  ("am3d", "http://schemas.microsoft.com/office/drawing/2017/model3d"),
  ("ahyp", "http://schemas.microsoft.com/office/drawing/2018/hyperlinkcolor"),
  ("c14", "http://schemas.microsoft.com/office/drawing/2007/8/2/chart"),
  ("cx", "http://schemas.microsoft.com/office/drawing/2014/chartex"),
  ("v", "urn:schemas-microsoft-com:vml"),
  ("o", "urn:schemas-microsoft-com:office:office"),
]

///|
/// The tokens of a whitespace-separated XML list (`xsd:list`), such as
/// `mc:Ignorable` or `Requires`.
pub fn xml_tokens(value : String) -> Array[String] {
  value
  .replace_all(old="\t", new=" ")
  .replace_all(old="\n", new=" ")
  .replace_all(old="\r", new=" ")
  .split(" ")
  .filter(token => !token.is_empty())
  .map(token => token.to_owned())
  .to_array()
}

///|
fn well_known_prefix_of_uri(uri : String) -> String? {
  for entry in well_known_namespace_prefixes {
    if entry.1 == uri {
      return Some(entry.0)
    }
  }
  None
}

///|
fn well_known_uri_of_prefix(prefix : String) -> String? {
  for entry in well_known_namespace_prefixes {
    if entry.0 == prefix {
      return Some(entry.1)
    }
  }
  None
}

///|
/// The prefix `uri` is currently bound to in this context, if any.
pub fn WriteCtx::prefix_of(self : WriteCtx, uri : String) -> String? {
  self.known_prefixes.get(uri)
}

///|
/// Forget the binding of `uri`, e.g. after closing the element that
/// declared it, so later siblings declare it again.
pub fn WriteCtx::forget_namespace(self : WriteCtx, uri : String) -> Unit {
  self.known_prefixes.remove(uri)
}
