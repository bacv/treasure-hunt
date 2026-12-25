use glassworks_net::pay::Call;
use logos_rust_sdk::LogosModuleSDK;
use serde_json::Value;
use std::time::Duration;

const LIMIT: Duration = Duration::from_secs(15);

pub fn caller() -> Call {
    Box::new(|method, args| {
        let node = LogosModuleSDK::new().plugin("blockchain_module");
        node.call_json_with_timeout(method, &args, LIMIT)
            .map_err(|error| format!("the blockchain module does not answer: {error}"))
            .and_then(crate::node::opened)
    })
}
