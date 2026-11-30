use std::{
    collections::HashMap,
    env, fs,
    io::{self, BufWriter, Write},
    os::unix::fs::OpenOptionsExt,
    path::Path,
    process,
};

fn invalid(message: impl Into<String>) -> io::Error {
    io::Error::new(io::ErrorKind::InvalidData, message.into())
}

fn merge(dir: &Path, destination: &Path) -> io::Result<()> {
    let mut files = Vec::new();
    for entry in fs::read_dir(dir)? {
        let entry = entry?;
        let name = entry.file_name();
        let name = name.to_string_lossy();
        if entry.file_type()?.is_file() && name.ends_with("_history") {
            files.push(entry.path());
        }
    }
    files.sort();

    let mut history = HashMap::new();
    let mut sequence = 0;
    for path in files {
        let data = fs::read(&path)?;
        let mut record = Vec::new();
        let mut start = 1;
        for (index, line) in data.split_inclusive(|&b| b == b'\n').enumerate() {
            record.extend_from_slice(line);
            // A backslash-newline continues the same history entry.
            if !line.ends_with(b"\n") || line.ends_with(b"\\\n") {
                continue;
            }
            let error = || {
                invalid(format!(
                    "{}: invalid header at line {start}",
                    path.display()
                ))
            };
            let end = record.iter().position(|&b| b == b';').ok_or_else(error)?;
            let header = std::str::from_utf8(&record[..end]).map_err(|_| error())?;
            let (time, duration) = header
                .strip_prefix(": ")
                .and_then(|s| s.split_once(':'))
                .ok_or_else(error)?;
            let timestamp = time.parse::<u64>().map_err(|_| error())?;
            duration.parse::<i64>().map_err(|_| error())?;

            // Use encounter order as a deterministic tie-breaker within a second.
            sequence += 1;
            let command = record[end + 1..].to_vec();
            let entry = history.entry(command).or_insert((0, 0, Vec::new()));
            if (timestamp, sequence) > (entry.0, entry.1) {
                *entry = (timestamp, sequence, record[..=end].to_vec());
            }
            record.clear();
            start = index + 2;
        }
        if !record.is_empty() {
            return Err(invalid(format!(
                "{}: incomplete record at line {start}",
                path.display()
            )));
        }
    }

    let mut entries: Vec<_> = history.into_iter().collect();
    entries.sort_unstable_by_key(|(_, (time, sequence, _))| (*time, *sequence));

    // The Zsh caller holds the local lock. Publish only a complete file.
    let temporary = destination.with_extension(format!("tmp-{}", process::id()));
    let file = fs::OpenOptions::new()
        .write(true)
        .create_new(true)
        .mode(0o600)
        .open(&temporary)?;
    let result = (|| {
        let mut out = BufWriter::new(file);
        for (command, (_, _, header)) in entries {
            out.write_all(&header)?;
            out.write_all(&command)?;
        }
        out.flush()?;
        drop(out);
        fs::rename(&temporary, destination)
    })();
    if result.is_err() {
        let _ = fs::remove_file(&temporary);
    }
    result
}

fn main() -> io::Result<()> {
    let args: Vec<_> = env::args_os().collect();
    if args.len() != 3 {
        return Err(invalid("usage: zsh-history-merge SOURCE_DIR DESTINATION"));
    }
    if let Err(error) = merge(Path::new(&args[1]), Path::new(&args[2])) {
        eprintln!("zsh-history-merge: {error}");
        process::exit(1);
    }
    Ok(())
}
