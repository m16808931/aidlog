;; AidLog - Tokenized Relief Logistics Management System
;; Manages distribution fleets, supply chains, and delivery operations for humanitarian relief

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-invalid-status (err u103))
(define-constant err-vehicle-busy (err u104))
(define-constant err-supply-depleted (err u105))
(define-constant err-mission-active (err u106))
(define-constant err-invalid-quantity (err u107))
(define-constant err-expired (err u108))
(define-constant err-already-exists (err u109))
(define-constant err-invalid-location (err u110))

;; Vehicle status codes
(define-constant status-available u1)
(define-constant status-in-transit u2)
(define-constant status-maintenance u3)
(define-constant status-retired u4)

;; Mission status codes
(define-constant mission-scheduled u1)
(define-constant mission-in-progress u2)
(define-constant mission-completed u3)
(define-constant mission-cancelled u4)

;; Supply status codes
(define-constant supply-stored u1)
(define-constant supply-in-transit u2)
(define-constant supply-delivered u3)
(define-constant supply-expired u4)

;; Data Variables
(define-data-var vehicle-counter uint u0)
(define-data-var supply-counter uint u0)
(define-data-var mission-counter uint u0)
(define-data-var total-deliveries uint u0)
(define-data-var total-supplies-distributed uint u0)

;; Data Maps

;; Fleet vehicle registry
(define-map vehicles
  { vehicle-id: uint }
  {
    vehicle-type: (string-ascii 50),
    capacity-kg: uint,
    operator: principal,
    status: uint,
    total-missions: uint,
    location-lat: int,
    location-lon: int,
    registration-block: uint,
    last-maintenance: uint
  }
)

;; Supply batch tracking
(define-map supply-batches
  { batch-id: uint }
  {
    supply-type: (string-ascii 100),
    quantity: uint,
    unit: (string-ascii 20),
    source-location: (string-ascii 100),
    destination: (string-ascii 100),
    expiration-block: uint,
    status: uint,
    created-by: principal,
    created-at: uint,
    current-holder: principal
  }
)

;; Delivery mission tracking
(define-map missions
  { mission-id: uint }
  {
    vehicle-id: uint,
    operator: principal,
    supply-batch-id: uint,
    destination-lat: int,
    destination-lon: int,
    destination-name: (string-ascii 100),
    scheduled-block: uint,
    started-block: uint,
    completed-block: uint,
    status: uint,
    distance-km: uint,
    recipient-signature: (optional (string-ascii 100))
  }
)

;; Operator roles and permissions
(define-map operators
  { operator: principal }
  {
    name: (string-ascii 50),
    role: (string-ascii 30),
    authorized: bool,
    missions-completed: uint,
    registered-at: uint
  }
)

;; Vehicle location history
(define-map location-history
  { vehicle-id: uint, timestamp: uint }
  {
    latitude: int,
    longitude: int,
    recorded-by: principal
  }
)

;; Supply transfer history
(define-map supply-transfers
  { batch-id: uint, transfer-id: uint }
  {
    from-holder: principal,
    to-holder: principal,
    transfer-block: uint,
    notes: (string-ascii 200)
  }
)

;; Read-only functions

(define-read-only (get-vehicle (vehicle-id uint))
  (map-get? vehicles { vehicle-id: vehicle-id })
)

(define-read-only (get-supply-batch (batch-id uint))
  (map-get? supply-batches { batch-id: batch-id })
)

(define-read-only (get-mission (mission-id uint))
  (map-get? missions { mission-id: mission-id })
)

(define-read-only (get-operator (operator principal))
  (map-get? operators { operator: operator })
)

(define-read-only (get-vehicle-location (vehicle-id uint) (timestamp uint))
  (map-get? location-history { vehicle-id: vehicle-id, timestamp: timestamp })
)

(define-read-only (get-supply-transfer (batch-id uint) (transfer-id uint))
  (map-get? supply-transfers { batch-id: batch-id, transfer-id: transfer-id })
)

(define-read-only (get-vehicle-counter)
  (ok (var-get vehicle-counter))
)

(define-read-only (get-supply-counter)
  (ok (var-get supply-counter))
)

(define-read-only (get-mission-counter)
  (ok (var-get mission-counter))
)

(define-read-only (get-total-deliveries)
  (ok (var-get total-deliveries))
)

(define-read-only (get-total-supplies-distributed)
  (ok (var-get total-supplies-distributed))
)

(define-read-only (is-vehicle-available (vehicle-id uint))
  (match (map-get? vehicles { vehicle-id: vehicle-id })
    vehicle (ok (is-eq (get status vehicle) status-available))
    err-not-found
  )
)

(define-read-only (is-operator-authorized (operator principal))
  (match (map-get? operators { operator: operator })
    op-data (ok (get authorized op-data))
    (ok false)
  )
)

;; Public functions

;; Register a new vehicle in the fleet
(define-public (register-vehicle (vehicle-type (string-ascii 50)) (capacity-kg uint) (operator principal) (location-lat int) (location-lon int))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (> capacity-kg u0) err-invalid-quantity)
    (let
      (
        (new-vehicle-id (+ (var-get vehicle-counter) u1))
      )
      (map-set vehicles
        { vehicle-id: new-vehicle-id }
        {
          vehicle-type: vehicle-type,
          capacity-kg: capacity-kg,
          operator: operator,
          status: status-available,
          total-missions: u0,
          location-lat: location-lat,
          location-lon: location-lon,
          registration-block: stacks-block-height,
          last-maintenance: stacks-block-height
        }
      )
      (var-set vehicle-counter new-vehicle-id)
      (ok new-vehicle-id)
    )
  )
)

;; Register an operator
(define-public (register-operator (operator principal) (name (string-ascii 50)) (role (string-ascii 30)))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-none (map-get? operators { operator: operator })) err-already-exists)
    (ok (map-set operators
      { operator: operator }
      {
        name: name,
        role: role,
        authorized: true,
        missions-completed: u0,
        registered-at: stacks-block-height
      }
    ))
  )
)

;; Create a new supply batch
(define-public (create-supply-batch 
    (supply-type (string-ascii 100)) 
    (quantity uint) 
    (unit (string-ascii 20))
    (source-location (string-ascii 100))
    (destination (string-ascii 100))
    (expiration-block uint)
  )
  (begin
    (asserts! (> quantity u0) err-invalid-quantity)
    (asserts! (> expiration-block stacks-block-height) err-invalid-status)
    (let
      (
        (new-batch-id (+ (var-get supply-counter) u1))
      )
      (map-set supply-batches
        { batch-id: new-batch-id }
        {
          supply-type: supply-type,
          quantity: quantity,
          unit: unit,
          source-location: source-location,
          destination: destination,
          expiration-block: expiration-block,
          status: supply-stored,
          created-by: tx-sender,
          created-at: stacks-block-height,
          current-holder: tx-sender
        }
      )
      (var-set supply-counter new-batch-id)
      (ok new-batch-id)
    )
  )
)

;; Schedule a delivery mission
(define-public (schedule-mission
    (vehicle-id uint)
    (supply-batch-id uint)
    (destination-lat int)
    (destination-lon int)
    (destination-name (string-ascii 100))
    (distance-km uint)
  )
  (let
    (
      (vehicle (unwrap! (map-get? vehicles { vehicle-id: vehicle-id }) err-not-found))
      (supply (unwrap! (map-get? supply-batches { batch-id: supply-batch-id }) err-not-found))
      (new-mission-id (+ (var-get mission-counter) u1))
    )
    (asserts! (is-eq (get status vehicle) status-available) err-vehicle-busy)
    (asserts! (is-eq (get status supply) supply-stored) err-invalid-status)
    (asserts! (< stacks-block-height (get expiration-block supply)) err-expired)
    (map-set missions
      { mission-id: new-mission-id }
      {
        vehicle-id: vehicle-id,
        operator: (get operator vehicle),
        supply-batch-id: supply-batch-id,
        destination-lat: destination-lat,
        destination-lon: destination-lon,
        destination-name: destination-name,
        scheduled-block: stacks-block-height,
        started-block: u0,
        completed-block: u0,
        status: mission-scheduled,
        distance-km: distance-km,
        recipient-signature: none
      }
    )
    (var-set mission-counter new-mission-id)
    (ok new-mission-id)
  )
)

;; Start a mission
(define-public (start-mission (mission-id uint))
  (let
    (
      (mission (unwrap! (map-get? missions { mission-id: mission-id }) err-not-found))
      (vehicle-id (get vehicle-id mission))
      (supply-batch-id (get supply-batch-id mission))
      (vehicle (unwrap! (map-get? vehicles { vehicle-id: vehicle-id }) err-not-found))
      (supply (unwrap! (map-get? supply-batches { batch-id: supply-batch-id }) err-not-found))
    )
    (asserts! (is-eq (get status mission) mission-scheduled) err-invalid-status)
    (asserts! (or (is-eq tx-sender contract-owner) (is-eq tx-sender (get operator mission))) err-unauthorized)
    (map-set missions
      { mission-id: mission-id }
      (merge mission { status: mission-in-progress, started-block: stacks-block-height })
    )
    (map-set vehicles
      { vehicle-id: vehicle-id }
      (merge vehicle { status: status-in-transit })
    )
    (map-set supply-batches
      { batch-id: supply-batch-id }
      (merge supply { status: supply-in-transit })
    )
    (ok true)
  )
)

;; Complete a mission
(define-public (complete-mission (mission-id uint) (recipient-signature (string-ascii 100)))
  (let
    (
      (mission (unwrap! (map-get? missions { mission-id: mission-id }) err-not-found))
      (vehicle-id (get vehicle-id mission))
      (supply-batch-id (get supply-batch-id mission))
      (vehicle (unwrap! (map-get? vehicles { vehicle-id: vehicle-id }) err-not-found))
      (supply (unwrap! (map-get? supply-batches { batch-id: supply-batch-id }) err-not-found))
      (operator-data (unwrap! (map-get? operators { operator: tx-sender }) err-unauthorized))
    )
    (asserts! (is-eq (get status mission) mission-in-progress) err-invalid-status)
    (asserts! (is-eq tx-sender (get operator mission)) err-unauthorized)
    (map-set missions
      { mission-id: mission-id }
      (merge mission { 
        status: mission-completed, 
        completed-block: stacks-block-height,
        recipient-signature: (some recipient-signature)
      })
    )
    (map-set vehicles
      { vehicle-id: vehicle-id }
      (merge vehicle { 
        status: status-available,
        total-missions: (+ (get total-missions vehicle) u1)
      })
    )
    (map-set supply-batches
      { batch-id: supply-batch-id }
      (merge supply { status: supply-delivered })
    )
    (map-set operators
      { operator: tx-sender }
      (merge operator-data {
        missions-completed: (+ (get missions-completed operator-data) u1)
      })
    )
    (var-set total-deliveries (+ (var-get total-deliveries) u1))
    (var-set total-supplies-distributed (+ (var-get total-supplies-distributed) (get quantity supply)))
    (ok true)
  )
)

;; Update vehicle location
(define-public (update-vehicle-location (vehicle-id uint) (latitude int) (longitude int))
  (let
    (
      (vehicle (unwrap! (map-get? vehicles { vehicle-id: vehicle-id }) err-not-found))
    )
    (asserts! (or (is-eq tx-sender contract-owner) (is-eq tx-sender (get operator vehicle))) err-unauthorized)
    (map-set vehicles
      { vehicle-id: vehicle-id }
      (merge vehicle { location-lat: latitude, location-lon: longitude })
    )
    (map-set location-history
      { vehicle-id: vehicle-id, timestamp: stacks-block-height }
      {
        latitude: latitude,
        longitude: longitude,
        recorded-by: tx-sender
      }
    )
    (ok true)
  )
)

;; Transfer supply custody
(define-public (transfer-supply (batch-id uint) (new-holder principal) (transfer-id uint) (notes (string-ascii 200)))
  (let
    (
      (supply (unwrap! (map-get? supply-batches { batch-id: batch-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender (get current-holder supply)) err-unauthorized)
    (asserts! (is-eq (get status supply) supply-stored) err-invalid-status)
    (map-set supply-batches
      { batch-id: batch-id }
      (merge supply { current-holder: new-holder })
    )
    (map-set supply-transfers
      { batch-id: batch-id, transfer-id: transfer-id }
      {
        from-holder: tx-sender,
        to-holder: new-holder,
        transfer-block: stacks-block-height,
        notes: notes
      }
    )
    (ok true)
  )
)

;; Update vehicle status
(define-public (update-vehicle-status (vehicle-id uint) (new-status uint))
  (let
    (
      (vehicle (unwrap! (map-get? vehicles { vehicle-id: vehicle-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (<= new-status status-retired) err-invalid-status)
    (map-set vehicles
      { vehicle-id: vehicle-id }
      (merge vehicle { status: new-status })
    )
    (ok true)
  )
)

;; Cancel mission
(define-public (cancel-mission (mission-id uint))
  (let
    (
      (mission (unwrap! (map-get? missions { mission-id: mission-id }) err-not-found))
      (vehicle-id (get vehicle-id mission))
      (supply-batch-id (get supply-batch-id mission))
      (vehicle (unwrap! (map-get? vehicles { vehicle-id: vehicle-id }) err-not-found))
      (supply (unwrap! (map-get? supply-batches { batch-id: supply-batch-id }) err-not-found))
    )
    (asserts! (or (is-eq tx-sender contract-owner) (is-eq tx-sender (get operator mission))) err-unauthorized)
    (asserts! (or (is-eq (get status mission) mission-scheduled) (is-eq (get status mission) mission-in-progress)) err-invalid-status)
    (map-set missions
      { mission-id: mission-id }
      (merge mission { status: mission-cancelled })
    )
    (if (is-eq (get status mission) mission-in-progress)
      (begin
        (map-set vehicles
          { vehicle-id: vehicle-id }
          (merge vehicle { status: status-available })
        )
        (map-set supply-batches
          { batch-id: supply-batch-id }
          (merge supply { status: supply-stored })
        )
      )
      true
    )
    (ok true)
  )
)

;; Record maintenance
(define-public (record-maintenance (vehicle-id uint))
  (let
    (
      (vehicle (unwrap! (map-get? vehicles { vehicle-id: vehicle-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set vehicles
      { vehicle-id: vehicle-id }
      (merge vehicle { 
        status: status-maintenance,
        last-maintenance: stacks-block-height
      })
    )
    (ok true)
  )
)

