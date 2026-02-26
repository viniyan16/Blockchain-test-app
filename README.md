### Ethereum blockchain analysis
We are using https://dashboard.alchemy.com/ to connect to the Ethereum Mainnet and extract data from the latest block. 

### The application
It uses Flask to structure all endpoints for management simplicity, with a .env file containing the environment variables and a .gitignore file to exclude virtual environment related files from the (possible) git repo. 
It also has requirements.txt file containing all libs necessary for running the application.
The Dockerfile is used to build the application, the .dockerignore allows the container to be lighter.
The pipeline is defined by .gitlab-ci.yml file, with build and deploy steps for dev and prod environments.
To run the application locally, is advised to activate the python virtual environment.
All infrastructure is detailed in the infra\cloudformation\scripts\README.MD file. It runs on EC2 instances.

## Endpoints
/latest-block returns basic transaction information (hash, sender, receiver) for the latest block
/latest-block/tx-count return the transaction count for the latest block
/latest-block/tx-grouped returns the transactions grouped and ordered by the most frequent receivers and senders
/latest-block/summary provides a structured aggregation of the latest Ethereum block, including total transaction count and sender/receiver frequency analysis, fulfilling the core requirements of the assessment

## Future improvements
Currently, the API only processes the latest block at request time.
A natural improvement would be to support querying a specific block number via an endpoint such as:

GET /block/<block_number>/summary

For blocks with a large number of transactions, sender and receiver lists may become very large.
Introducing pagination or configurable limits (e.g. top N senders/receivers) would improve performance and response size.

The latest block is fetched and processed on every request.
Adding an in-memory cache (e.g. Redis or local TTL cache) could significantly reduce repeated RPC calls and improve response time.

The application currently relies on a single RPC provider.
Introducing a fallback mechanism (e.g. multiple RPC endpoints) and retry logic would increase reliability in case of transient provider failures.

Error handling is intentionally minimal.
Potential improvements include:
- Structured error responses
- Request-level logging
- Metrics collection (e.g. request latency, RPC error rates)

### DevOps/SRE/Platform Engineering

The architecture could be extended to support other EVM-compatible chains (e.g. Polygon, Arbitrum, Optimism) by parameterizing the RPC endpoint and chain configuration.

The application is hosted on EC2, but could be deployed to lambda functions as well depending on business requirements.

There could be scripts automating the key pair creation in the VMs, if the EC2 instance is maintained. 

Observability and monitoring are currently limited, depending on cloudwatch integration. Metrics are available by default, but traces and logs have to be manually integrated.

If it requires connection with other microservices, Kubernetes could be used as the application is packaged using Docker.

Scaling is not configured for this EC2 instance, could be done by adding a Scaling Group for the EC2 instance or moving it to Kubernetes/ECS/Lambda.

We could add redis caching for performance, which would need Docker compose or ECS migration.

Add database, ETL/ML tools like Kinesis.

Add a vault to store sensitive runtime environment variables, using SSM for example.

Add a WAF.



