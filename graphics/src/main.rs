use std::io::{self, BufRead, BufWriter, Write};

use serde_json::{json, Value};

fn main() -> io::Result<()> {
    let input = io::stdin().lock();
    let mut output = BufWriter::new(io::stdout().lock());
    eprintln!("Graphics Trial starting");

    for line in input.lines() {
        let Ok(request) = serde_json::from_str::<Value>(&line?) else {
            continue;
        };
        let (Some(id), Some(method)) = (request.get("id"), request["method"].as_str()) else {
            continue;
        };

        let mut reply = json!({"jsonrpc": "2.0", "id": id});
        match method {
            "initialize" => {
                reply["result"] = json!({
                    "protocolVersion": "2025-06-18",
                    "serverInfo": {
                        "name": "Graphics Trial",
                        "version": env!("CARGO_PKG_VERSION"),
                    },
                    "capabilities": {"tools": {}},
                });
            }
            "tools/list" => reply["result"] = json!({"tools": []}),
            "ping" => reply["result"] = json!({}),
            _ => reply["error"] = json!({"code": -32601, "message": "Method not found"}),
        }
        serde_json::to_writer(&mut output, &reply)?;
        writeln!(output)?;
        output.flush()?;
    }

    eprintln!("Graphics Trial exiting");
    Ok(())
}
