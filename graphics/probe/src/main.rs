use minerva_media_client::{
    GenerateRequest, InputFile, MediaError, MediaGenClient, MediaGenConfig,
};
use serde_json::json;
use std::env;
use std::fs;
use std::io::{self, Write};
use std::path::Path;
use std::process::ExitCode;
use std::time::Duration;

const PNG: &[u8] = b"\x89PNG\r\n\x1a\n";

fn error_kind(error: MediaError) -> &'static str {
    match error {
        MediaError::Auth(_) => "auth",
        MediaError::Connect(_) => "connect",
        MediaError::Register(_) => "register",
        MediaError::Remote(_) => "remote",
        MediaError::Timeout => "timeout",
        MediaError::Protocol(_) => "protocol",
    }
}

fn input_file(path: &str, role: &str) -> Result<InputFile, &'static str> {
    let bytes = fs::read(Path::new(path)).map_err(|_| "input read failed")?;
    if !bytes.starts_with(PNG) {
        return Err("input is not a PNG");
    }
    Ok(InputFile {
        filename: format!("{role}.png"),
        role: role.to_owned(),
        bytes,
        content_type: "image/png".to_owned(),
    })
}

fn request(files: Vec<InputFile>, empty_latent: bool) -> GenerateRequest {
    let create = files.is_empty();
    let prompt = if create {
        "A simple dark blue square centered on a plain light gray background."
    } else if empty_latent {
        "Place the shapes from both reference images side by side on a plain light gray background."
    } else {
        "Keep the first image as the layout. Add the red circle from the second image beside the blue square."
    };
    GenerateRequest {
        topic: "media_gen/qwen_2511_flex".to_owned(),
        workflow: "qwen_2511_flex".to_owned(),
        params: json!({
            "positive_prompt": prompt,
            "negative_prompt": "",
            "width": 512,
            "height": 512,
            "steps": 4,
            "cfg": 1.0,
            "denoise": if create { 1.0 } else { 0.75 },
            "use_empty_latent": empty_latent,
            "use_empty_image1": create,
            "use_empty_image2": create,
            "use_empty_image3": true,
        }),
        files,
    }
}

fn generate(client: &mut MediaGenClient, mode: &str, req: GenerateRequest) -> bool {
    println!("{mode} attempt files={}", req.files.len());
    if io::stdout().flush().is_err() {
        return false;
    }
    match client.generate(req, &mut |_| {}) {
        Ok(artifacts) => {
            let pngs = artifacts
                .iter()
                .filter(|artifact| artifact.bytes.starts_with(PNG))
                .count();
            println!("{mode} completed outputs={} pngs={pngs}", artifacts.len());
            pngs > 0
        }
        Err(error) => {
            println!("{mode} failed kind={}", error_kind(error));
            false
        }
    }
}

fn run() -> Result<(), &'static str> {
    let args: Vec<String> = env::args().skip(1).collect();
    let (mode, operation, image1, image2) = match args.as_slice() {
        [mode, operation, image1, image2]
            if matches!(mode.as_str(), "fake" | "live")
                && matches!(operation.as_str(), "gate" | "edit") =>
        {
            (mode, operation, image1, image2)
        }
        _ => return Err("usage: graphics-media-probe fake|live gate|edit image1.png image2.png"),
    };
    let edit = request(
        vec![input_file(image1, "image1")?, input_file(image2, "image2")?],
        operation == "gate",
    );
    let mut cfg = MediaGenConfig {
        request_timeout: Duration::from_secs(120),
        recv_timeout: Duration::from_secs(2),
        ..Default::default()
    };
    let (username, password) = if mode == "fake" {
        cfg.login_url = "http://127.0.0.1:19828/v1/login".to_owned();
        cfg.ws_url = "ws://127.0.0.1:19829/connect".to_owned();
        ("fake".to_owned(), "fixture".to_owned())
    } else {
        (
            env::var("MINERVA_TEST_USERNAME").unwrap_or_else(|_| "fleet-e2e".to_owned()),
            env::var("MINERVA_TEST_PASSWORD").map_err(|_| "test credential unavailable")?,
        )
    };
    let credentials = MediaGenClient::login(&cfg, &username, &password).map_err(error_kind)?;
    drop(password);
    let mut client = MediaGenClient::connect(cfg, credentials).map_err(error_kind)?;
    let created = operation == "edit" || generate(&mut client, "create", request(Vec::new(), true));
    let operation_name = if operation == "gate" {
        "compose2"
    } else {
        "edit"
    };
    let edited = generate(&mut client, operation_name, edit);
    if created && edited {
        Ok(())
    } else {
        Err("one or more generations failed")
    }
}

fn main() -> ExitCode {
    match run() {
        Ok(()) => ExitCode::SUCCESS,
        Err(reason) => {
            eprintln!("{reason}");
            ExitCode::FAILURE
        }
    }
}
