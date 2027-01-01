use std::borrow::Cow;
use std::collections::HashMap;
use std::fs;
use std::io::{self, BufRead, Write};
use std::path::{Path, PathBuf};
use std::sync::{mpsc, Arc, Mutex};
use std::thread;
use std::time::{Duration, Instant};

use arboard::{Clipboard, ImageData};
use minerva_media_client::{
    Credentials, GenerateRequest, InputFile, MediaError, MediaGenClient, MediaGenConfig,
    Progress,
};
use serde::Deserialize;
use serde_json::{json, Value};

const GENERATE: &str = "minerva_graphics_generate_picture_file";
const COPY: &str = "minerva_graphics_copy_picture_file";
const MAX_PICTURE_BYTES: u64 = 64 * 1024 * 1024;
const MAX_GENERATIONS: usize = 4;
const ACCOUNT_WAIT: Duration = Duration::from_secs(40);
const SUBMISSION_WINDOW: Duration = Duration::from_secs(45);

#[derive(Deserialize)]
struct Job {
    job: String,
    data_directory: PathBuf,
    topic: String,
    workflow: String,
    parameters: Value,
    files: Vec<JobFile>,
}

#[derive(Deserialize)]
struct JobFile {
    file: String,
    filename: String,
    role: String,
}

#[derive(Deserialize)]
struct CopyJob {
    job: String,
    data_directory: PathBuf,
}

struct PendingGeneration {
    reply_id: Value,
    folder: PathBuf,
    request: GenerateRequest,
    started: Instant,
}

fn write_message(message: &Value) -> io::Result<()> {
    let mut output = io::stdout().lock();
    serde_json::to_writer(&mut output, message)?;
    writeln!(output)?;
    output.flush()
}

fn reply(id: Value, result: Value) -> io::Result<()> {
    write_message(&json!({"jsonrpc": "2.0", "id": id, "result": result}))
}

fn finish_tool(id: Value, result: Result<Value, ToolFailure>) -> io::Result<()> {
    let (value, is_error) = match result {
        Ok(value) => (value, false),
        Err(error) => (
            json!({"success": false, "error_code": error.code, "error_message": error.message}),
            true,
        ),
    };
    reply(
        id,
        json!({
            "content": [{"type": "text", "text": value.to_string()}],
            "structuredContent": value,
            "isError": is_error,
        }),
    )
}

struct ToolFailure {
    code: &'static str,
    message: Cow<'static, str>,
}

impl ToolFailure {
    fn new(code: &'static str, message: impl Into<Cow<'static, str>>) -> Self {
        Self {
            code,
            message: message.into(),
        }
    }
}

fn job_directory(data_directory: &Path, id: &str) -> Result<PathBuf, ToolFailure> {
    let invalid = || ToolFailure::new("invalid_job", "The Graphics request folder is unavailable.");
    if id.is_empty()
        || id.len() > 100
        || !id.bytes().all(|byte| byte.is_ascii_digit() || byte == b'-')
    {
        return Err(invalid());
    }
    let base = data_directory.canonicalize().map_err(|_| invalid())?;
    if !base.ends_with(Path::new("plugins").join("data").join("graphics")) {
        return Err(invalid());
    }
    let requested_root = base.join("picture-requests");
    let root = requested_root.canonicalize().map_err(|_| invalid())?;
    let folder = root.join(id).canonicalize().map_err(|_| invalid())?;
    if root != requested_root || folder != root.join(id) || !folder.is_dir() {
        return Err(invalid());
    }
    Ok(folder)
}

fn read_png(folder: &Path, filename: &str) -> Result<Vec<u8>, ToolFailure> {
    let invalid = || {
        ToolFailure::new(
            "invalid_image",
            "Graphics could not read the input picture.",
        )
    };
    let path = folder
        .join(filename)
        .canonicalize()
        .map_err(|_| invalid())?;
    if path.parent() != Some(folder) || !path.is_file() {
        return Err(invalid());
    }
    if path.metadata().map_err(|_| invalid())?.len() > MAX_PICTURE_BYTES {
        return Err(ToolFailure::new(
            "image_too_large",
            "The input picture is too large.",
        ));
    }
    let bytes = fs::read(path).map_err(|_| invalid())?;
    if !bytes.starts_with(b"\x89PNG\r\n\x1a\n") {
        return Err(invalid());
    }
    Ok(bytes)
}

fn prepare_generation(reply_id: Value, arguments: Value) -> Result<PendingGeneration, ToolFailure> {
    let invalid = || {
        ToolFailure::new(
            "invalid_request",
            "The Graphics generation request was invalid.",
        )
    };
    let job: Job = serde_json::from_value(arguments).map_err(|_| invalid())?;
    if job.topic != format!("media_gen/{}", job.workflow)
        || !matches!(
            job.workflow.as_str(),
            "z_turbo_image_generate"
                | "image_generation"
                | "image_editing"
                | "image_selective_editing"
                | "image_outpainting"
                | "qwen_2511_flex"
        )
        || !job.parameters.is_object()
        || job.files.len() > 8
    {
        return Err(invalid());
    }
    let folder = job_directory(&job.data_directory, &job.job)?;
    let mut files = Vec::with_capacity(job.files.len());
    for (index, input) in job.files.iter().enumerate() {
        if input.file != format!("input-{index}.png")
            || !matches!(
                input.role.as_str(),
                "image" | "mask" | "image1" | "image2" | "image3" | "control"
            )
        {
            return Err(invalid());
        }
        files.push(InputFile {
            bytes: read_png(&folder, &input.file)?,
            filename: input.filename.clone(),
            role: input.role.clone(),
            content_type: "image/png".to_owned(),
        });
    }
    for input in &job.files {
        remove_input(&folder, &input.file)?;
    }
    Ok(PendingGeneration {
        reply_id,
        folder,
        request: GenerateRequest {
            topic: job.topic,
            workflow: job.workflow,
            params: job.parameters,
            files,
        },
        started: Instant::now(),
    })
}

fn remove_input(folder: &Path, filename: &str) -> Result<(), ToolFailure> {
    fs::remove_file(folder.join(filename)).map_err(|_| {
        ToolFailure::new(
            "input_cleanup_failed",
            "Graphics could not remove a temporary input picture.",
        )
    })
}

fn credentials(response: &Value) -> Result<Credentials, ToolFailure> {
    let unavailable = || {
        ToolFailure::new(
        "account_unavailable",
        "Graphics could not start an account session. Connect your TurnRock account in Minerva Preferences.",
    )
    };
    let result = &response["result"];
    if result["success"].as_bool() != Some(true) {
        return Err(unavailable());
    }
    let values = &result["result"];
    let field = |name: &str| {
        values[name]
            .as_str()
            .filter(|value| !value.is_empty())
            .map(str::to_owned)
            .ok_or_else(unavailable)
    };
    Ok(Credentials {
        ws_url: field("ws_url")?,
        client_id: field("client_id")?,
        token: field("token")?,
    })
}

fn generate(
    folder: &Path,
    request: GenerateRequest,
    credentials: Credentials,
    started: Instant,
) -> Result<Value, ToolFailure> {
    let config = MediaGenConfig {
        request_timeout: Duration::from_secs(300),
        recv_timeout: Duration::from_secs(30),
        ..MediaGenConfig::default()
    };
    let mut private_values = vec![credentials.token.clone(), credentials.client_id.clone()];
    for key in ["positive_prompt", "negative_prompt"] {
        if let Some(value) = request.params[key]
            .as_str()
            .filter(|value| !value.is_empty())
        {
            private_values.push(value.to_owned());
        }
    }
    let mut client = MediaGenClient::connect(config, credentials).map_err(|_| {
        ToolFailure::new(
            "connection_failed",
            "Graphics could not connect to the image service.",
        )
    })?;
    if started.elapsed() >= SUBMISSION_WINDOW {
        return Err(account_timeout());
    }
    // The panel shows the last line while it waits. When not even that can be written,
    // the picture could not be kept either.
    let stage = folder.join("stage.txt");
    fs::write(&stage, "sent").map_err(|_| {
        ToolFailure::new(
            "output_unavailable",
            "Graphics cannot write to its request folder, so no picture was requested.",
        )
    })?;
    let mut tell = |Progress::Notification(message): Progress| {
        let _ = fs::write(&stage, message.lines().next().unwrap_or_default());
    };
    let answer = client.generate(request, &mut tell);
    let _ = fs::remove_file(&stage);
    let artifacts = answer.map_err(|error| match error {
        MediaError::Remote(reason) => ToolFailure::new(
            "service_refused",
            public_service_reason(&reason, &private_values),
        ),
        MediaError::Timeout => ToolFailure::new(
            "generation_timeout",
            "The image service did not reply in time. It may still have made the picture and charged for it.",
        ),
        _ => ToolFailure::new(
            "generation_failed",
            "The image service could not return a picture. It may still have processed the request.",
        ),
    })?;
    let no_picture =
        || ToolFailure::new("no_picture", "The image service did not return a picture.");
    let picture = artifacts
        .into_iter()
        .next()
        .filter(|item| !item.bytes.is_empty())
        .ok_or_else(no_picture)?;
    let draft = folder.join("result.partial");
    let mut output = fs::OpenOptions::new()
        .write(true)
        .create_new(true)
        .open(&draft)
        .map_err(|_| {
            ToolFailure::new(
                "output_unavailable",
                "Graphics could not save the generated picture.",
            )
        })?;
    output.write_all(&picture.bytes).map_err(|_| {
        ToolFailure::new(
            "output_unavailable",
            "Graphics could not save the generated picture.",
        )
    })?;
    drop(output);
    fs::rename(draft, folder.join("result.png")).map_err(|_| {
        ToolFailure::new(
            "output_unavailable",
            "Graphics could not finish saving the generated picture.",
        )
    })?;
    Ok(json!({"success": true, "filename": picture.filename}))
}

fn public_service_reason(reason: &str, private_values: &[String]) -> String {
    let mut clean = reason.to_owned();
    for value in private_values {
        clean = clean.replace(value, "[private]");
        if let Ok(escaped) = serde_json::to_string(value) {
            clean = clean.replace(escaped.trim_matches('"'), "[private]");
        }
    }
    let line = clean.lines().next().unwrap_or_default();
    let lowered = line.to_ascii_lowercase();
    let end = [
        "{",
        "prompt:",
        "prompt=",
        "token:",
        "token=",
        "authorization:",
        "bearer ",
    ]
    .iter()
    .filter_map(|marker| lowered.find(marker))
    .min()
    .unwrap_or(line.len());
    let detail: String = line[..end]
        .chars()
        .filter(|ch| !ch.is_control())
        .take(300)
        .collect();
    if detail.trim().is_empty() {
        "The image service declined the request.".to_owned()
    } else {
        detail.trim().to_owned()
    }
}

fn copy(arguments: Value, clipboard: &mut Option<Clipboard>) -> Result<Value, ToolFailure> {
    let unavailable = || {
        ToolFailure::new(
            "clipboard_unavailable",
            "Graphics could not copy the picture to the clipboard.",
        )
    };
    let job: CopyJob = serde_json::from_value(arguments).map_err(|_| unavailable())?;
    let folder = job_directory(&job.data_directory, &job.job)?;
    let bytes = read_png(&folder, "input-0.png")?;
    let image = image::load_from_memory_with_format(&bytes, image::ImageFormat::Png)
        .map_err(|_| unavailable())?
        .into_rgba8();
    remove_input(&folder, "input-0.png")?;
    let _ = fs::remove_dir(&folder);
    let data = ImageData {
        width: image.width() as usize,
        height: image.height() as usize,
        bytes: Cow::Owned(image.into_raw()),
    };
    if clipboard.is_none() {
        *clipboard = Some(Clipboard::new().map_err(|_| unavailable())?);
    }
    clipboard
        .as_mut()
        .ok_or_else(unavailable)?
        .set_image(data)
        .map_err(|_| unavailable())?;
    Ok(json!({"success": true}))
}

fn account_timeout() -> ToolFailure {
    ToolFailure::new(
        "account_timeout",
        "Graphics could not connect to the account in time. No picture was requested.",
    )
}

fn expire_pending(
    pending: &mut HashMap<String, PendingGeneration>,
    active: &Mutex<usize>,
) -> io::Result<()> {
    let expired: Vec<_> = pending
        .iter()
        .filter(|(_, job)| job.started.elapsed() >= ACCOUNT_WAIT)
        .map(|(key, _)| key.clone())
        .collect();
    for key in expired {
        if let Some(job) = pending.remove(&key) {
            *active.lock().map_err(|_| io::ErrorKind::Other)? -= 1;
            let _ = fs::remove_dir(job.folder);
            finish_tool(job.reply_id, Err(account_timeout()))?;
        }
    }
    Ok(())
}

fn main() -> io::Result<()> {
    let mut clipboard = None;
    let mut pending: HashMap<String, PendingGeneration> = HashMap::new();
    let active = Arc::new(Mutex::new(0usize));
    let mut next_capability = 0;
    let (send, input) = mpsc::sync_channel(8);
    thread::spawn(move || {
        for line in io::stdin().lock().lines() {
            if send.send(line).is_err() {
                break;
            }
        }
    });
    loop {
        expire_pending(&mut pending, &active)?;
        let line = match input.recv_timeout(Duration::from_secs(1)) {
            Ok(line) => line,
            Err(mpsc::RecvTimeoutError::Timeout) => continue,
            Err(mpsc::RecvTimeoutError::Disconnected) => break,
        };
        expire_pending(&mut pending, &active)?;
        let Ok(request) = serde_json::from_str::<Value>(&line?) else {
            continue;
        };
        let Some(id) = request.get("id").cloned() else {
            continue;
        };
        let Some(method) = request["method"].as_str() else {
            if let Some(job) = id.as_str().and_then(|key| pending.remove(key)) {
                let active = Arc::clone(&active);
                thread::spawn(move || {
                    let result = credentials(&request).and_then(|account| {
                        generate(&job.folder, job.request, account, job.started)
                    });
                    if result
                        .as_ref()
                        .is_err_and(|error| error.code != "output_unavailable")
                    {
                        let _ = fs::remove_dir(&job.folder);
                    }
                    if let Ok(mut count) = active.lock() {
                        *count -= 1;
                    }
                    let _ = finish_tool(job.reply_id, result);
                });
            }
            continue;
        };
        match method {
            "initialize" => reply(
                id,
                json!({
                    "protocolVersion": "2025-06-18",
                    "serverInfo": {"name": "Graphics", "version": env!("CARGO_PKG_VERSION")},
                    "capabilities": {"tools": {}},
                }),
            )?,
            // The scene broker dispatches declared channels directly. Publishing
            // these operations here would also register them as chat tools.
            "tools/list" => reply(id, json!({"tools": []}))?,
            "ping" => reply(id, json!({}))?,
            "tools/call" => {
                let arguments = request["params"]["arguments"].clone();
                match request["params"]["name"].as_str() {
                    Some(GENERATE) => {
                        let mut count = active.lock().map_err(|_| io::ErrorKind::Other)?;
                        if *count >= MAX_GENERATIONS {
                            finish_tool(
                                id,
                                Err(ToolFailure::new(
                                    "busy",
                                    "Graphics is already processing several pictures.",
                                )),
                            )?;
                            continue;
                        }
                        let prepared = match prepare_generation(id.clone(), arguments) {
                            Ok(prepared) => prepared,
                            Err(error) => {
                                finish_tool(id, Err(error))?;
                                continue;
                            }
                        };
                        next_capability += 1;
                        let call_id = format!("graphics-account-{next_capability}");
                        write_message(&json!({
                            "jsonrpc": "2.0", "id": call_id, "method": "minerva/capability",
                            "params": {"capability": "host.core.session", "args": {}, "parent_request_id": id},
                        }))?;
                        pending.insert(call_id, prepared);
                        *count += 1;
                    }
                    Some(COPY) => finish_tool(id, copy(arguments, &mut clipboard))?,
                    _ => finish_tool(
                        id,
                        Err(ToolFailure::new(
                            "unknown_tool",
                            "Unknown Graphics operation.",
                        )),
                    )?,
                }
            }
            _ => write_message(&json!({
                "jsonrpc": "2.0", "id": id, "error": {"code": -32601, "message": "Method not found"},
            }))?,
        }
    }
    Ok(())
}
