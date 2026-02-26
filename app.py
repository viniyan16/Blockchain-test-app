import os
import requests
from flask import Flask, jsonify
from dotenv import load_dotenv
from collections import Counter

load_dotenv() 

app = Flask(__name__)

RPC_URL = os.getenv("ETH_RPC_URL")

if not RPC_URL:
    raise RuntimeError("Environemnt variable ETH_RPC_URL not defined")

HEADERS = {
    "Content-Type": "application/json"
}


def rpc_call(method, params):
    payload = {
        "jsonrpc": "2.0",
        "method": method,
        "params": params,
        "id": 1
    }

    response = requests.post(
        RPC_URL,
        json=payload,
        headers=HEADERS,
        timeout=10
    )
    response.raise_for_status()

    data = response.json()

    if "error" in data:
        raise RuntimeError(data["error"])

    return data["result"]


def get_latest_block_with_transactions():
    latest_block_hex = rpc_call("eth_blockNumber", [])
    latest_block_number = int(latest_block_hex, 16)

    block = rpc_call(
        "eth_getBlockByNumber",
        [hex(latest_block_number), True]
    )

    return block


@app.route("/latest-block", methods=["GET"])
def latest_block():
    try:
        block = get_latest_block_with_transactions()

        transactions = block["transactions"]

        response = {
            "block_number": int(block["number"], 16),
            "total_transactions": len(transactions),
            "transactions": [
                {
                    "hash": tx["hash"],
                    "from": tx["from"],
                    "to": tx["to"]
                }
                for tx in transactions
            ]
        }

        return jsonify(response), 200

    except Exception as e:
        return jsonify({
            "error": str(e)
        }), 500

@app.route("/latest-block/tx-count", methods=["GET"])
def latest_block_tx_count():
    try:
        block = get_latest_block_with_transactions()

        response = {
            "block_number": int(block["number"], 16),
            "transaction_count": len(block["transactions"])
        }

        return jsonify(response), 200

    except Exception as e:
        return jsonify({
            "error": str(e)
        }), 500

@app.route("/latest-block/tx-grouped", methods=["GET"])
def latest_block_grouped_transactions():
    try:
        block = get_latest_block_with_transactions()
        transactions = block["transactions"]

        sender_counter = Counter()
        receiver_counter = Counter()

        for tx in transactions:
            sender = tx.get("from")
            receiver = tx.get("to")

            if sender:
                sender_counter[sender] += 1

            # `to` can be None in contract creation
            if receiver:
                receiver_counter[receiver] += 1

        response = {
            "block_number": int(block["number"], 16),
            "total_transactions": len(transactions),
            "senders": [
                {"address": address, "count": count}
                for address, count in sender_counter.most_common()
            ],
            "receivers": [
                {"address": address, "count": count}
                for address, count in receiver_counter.most_common()
            ]
        }

        return jsonify(response), 200

    except Exception as e:
        return jsonify({"error": str(e)}), 500

@app.route("/latest-block/summary", methods=["GET"])
def latest_block_summary():
    try:
        block = get_latest_block_with_transactions()
        transactions = block["transactions"]

        sender_counter = Counter()
        receiver_counter = Counter()

        for tx in transactions:
            if tx.get("from"):
                sender_counter[tx["from"]] += 1
            if tx.get("to"):
                receiver_counter[tx["to"]] += 1

        response = {
            "block": {
                "number": int(block["number"], 16),
                "hash": block.get("hash")
            },
            "summary": {
                "total_transactions": len(transactions),
                "unique_senders": len(sender_counter),
                "unique_receivers": len(receiver_counter)
            },
            "senders": [
                {
                    "address": address,
                    "transaction_count": count
                }
                for address, count in sender_counter.most_common()
            ],
            "receivers": [
                {
                    "address": address,
                    "transaction_count": count
                }
                for address, count in receiver_counter.most_common()
            ]
        }

        return jsonify(response), 200

    except Exception as e:
        return jsonify({"error": str(e)}), 500


if __name__ == "__main__":
    app.run(host="0.0.0.0", port=5000, debug=True)
