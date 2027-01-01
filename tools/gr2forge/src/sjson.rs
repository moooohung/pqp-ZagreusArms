//! The game's relaxed JSON. Numbers keep their source text.

use anyhow::{Context, Result, bail};
use std::fmt::Write;

#[derive(Clone, Debug, PartialEq)]
pub enum Value {
    Text(String),
    Bare(String),
    List(Vec<Value>),
    Table(Vec<(String, Value)>),
}

impl Value {
    pub fn get(&self, key: &str) -> Option<&Value> {
        match self {
            Value::Table(rows) => rows.iter().find(|(k, _)| k == key).map(|(_, v)| v),
            _ => None,
        }
    }

    pub fn text(&self) -> Option<&str> {
        match self {
            Value::Text(s) => Some(s),
            _ => None,
        }
    }

    pub fn list(&self) -> &[Value] {
        match self {
            Value::List(rows) => rows,
            _ => &[],
        }
    }

    pub fn name(&self) -> Option<&str> {
        self.get("Name")?.text()
    }

    pub fn is(&self, key: &str, bare: &str) -> bool {
        matches!(self.get(key), Some(Value::Bare(b)) if b == bare)
    }

    pub fn write(&self, out: &mut String, depth: usize) {
        let pad = "\t".repeat(depth);
        match self {
            Value::Text(s) => write!(out, "\"{s}\"").unwrap(),
            Value::Bare(s) => out.push_str(s),
            Value::List(rows) => {
                out.push_str("[\n");
                for v in rows {
                    write!(out, "{pad}\t").unwrap();
                    v.write(out, depth + 1);
                    out.push('\n');
                }
                write!(out, "{pad}]").unwrap();
            }
            Value::Table(rows) => {
                out.push_str("{\n");
                for (k, v) in rows {
                    write!(out, "{pad}\t{k} = ").unwrap();
                    v.write(out, depth + 1);
                    out.push('\n');
                }
                write!(out, "{pad}}}").unwrap();
            }
        }
    }
}

struct Reader<'a> {
    s: &'a str,
    at: usize,
}

impl<'a> Reader<'a> {
    fn rest(&self) -> &'a str {
        &self.s[self.at..]
    }

    fn skip(&mut self) -> Result<()> {
        loop {
            let rest = self.rest();
            let trimmed = rest.trim_start_matches(|c: char| c.is_whitespace() || matches!(c, ',' | ';' | '\u{feff}'));
            self.at += rest.len() - trimmed.len();
            if trimmed.starts_with("/*") {
                self.at += trimmed.find("*/").context("open comment")? + 2;
            } else if trimmed.starts_with("//") {
                self.at += trimmed.find('\n').unwrap_or(trimmed.len());
            } else {
                return Ok(());
            }
        }
    }

    fn token(&mut self) -> Result<Value> {
        for (open, close) in [("\"\"\"", "\"\"\""), ("[=[", "]=]")] {
            if let Some(body) = self.rest().strip_prefix(open) {
                let n = body.find(close).context("open string")?;
                let text = body[..n].to_owned();
                self.at += open.len() + n + close.len();
                return Ok(Value::Text(text));
            }
        }
        if let Some(body) = self.rest().strip_prefix('"') {
            let mut escaped = false;
            let n = body
                .find(|c| {
                    let end = c == '"' && !escaped;
                    escaped = c == '\\' && !escaped;
                    end
                })
                .context("open string")?;
            let text = body[..n].to_owned();
            self.at += n + 2;
            return Ok(Value::Text(text));
        }
        let rest = self.rest();
        let n = rest
            .find(|c: char| c.is_whitespace() || matches!(c, ',' | ';' | '=' | ':' | '{' | '}' | '[' | ']'))
            .unwrap_or(rest.len());
        if n == 0 {
            bail!("bad token at byte {}: {:.40}", self.at, rest);
        }
        let text = rest[..n].to_owned();
        self.at += n;
        Ok(Value::Bare(text))
    }

    fn table(&mut self) -> Result<Value> {
        let mut rows = Vec::new();
        loop {
            self.skip()?;
            if self.rest().is_empty() {
                return Ok(Value::Table(rows));
            }
            if self.rest().starts_with('}') {
                self.at += 1;
                return Ok(Value::Table(rows));
            }
            let (Value::Text(key) | Value::Bare(key)) = self.token()? else { unreachable!() };
            self.skip()?;
            if self.rest().starts_with(['=', ':']) {
                self.at += 1;
            }
            let value = self.value()?;
            match rows.iter_mut().find(|(k, _)| *k == key) {
                Some(row) => row.1 = value,
                None => rows.push((key, value)),
            }
        }
    }

    fn value(&mut self) -> Result<Value> {
        self.skip()?;
        if self.rest().starts_with('{') {
            self.at += 1;
            return self.table();
        }
        if self.rest().starts_with('[') && !self.rest().starts_with("[=[") {
            self.at += 1;
            let mut rows = Vec::new();
            loop {
                self.skip()?;
                if self.rest().starts_with(']') {
                    self.at += 1;
                    return Ok(Value::List(rows));
                }
                rows.push(self.value()?);
            }
        }
        self.token()
    }
}

pub fn parse(s: &str) -> Result<Value> {
    let mut r = Reader { s, at: 0 };
    r.skip()?;
    if r.rest().starts_with('{') {
        r.at += 1;
    }
    r.table()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn keeps_numbers_and_skips_comments() {
        let v = parse("{ A = [ /* x */ { Name = \"n\" Speed = 0.10 // y\n On = true } ] }").unwrap();
        let row = &v.get("A").unwrap().list()[0];
        assert_eq!(row.name(), Some("n"));
        assert_eq!(row.get("Speed"), Some(&Value::Bare("0.10".into())));
        let mut out = String::new();
        v.write(&mut out, 0);
        assert_eq!(parse(&out).unwrap(), v);
    }
}
