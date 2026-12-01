mod tools;
mod visual_diff;

use clap::Parser;
use rmcp::ServiceExt;
use rmcp::transport::stdio;
use std::path::PathBuf;
use tools::RwordDevServer;

#[derive(Debug, Parser)]
#[command(
    name = "rword-dev-mcp",
    about = "Official Rust rmcp server for rword v3 development"
)]
struct Cli {
    /// Path to the rword workspace root.
    #[arg(long, default_value = ".")]
    workspace: PathBuf,
}

#[tokio::main]
async fn main() -> anyhow::Result<()> {
    tracing_subscriber::fmt()
        .with_writer(std::io::stderr)
        .with_ansi(false)
        .init();

    let cli = Cli::parse();
    let workspace = std::fs::canonicalize(&cli.workspace).unwrap_or(cli.workspace);
    let service = RwordDevServer::new(workspace).serve(stdio()).await?;
    service.waiting().await?;
    Ok(())
}
