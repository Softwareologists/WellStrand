import Flutter
import HealthKit
import LocalAuthentication
import Security
import UIKit
import UniformTypeIdentifiers
import UserNotifications
import os

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate, UIDocumentPickerDelegate, UIAdaptivePresentationControllerDelegate {
  private let deviceCapabilityChannelName = "tech.softwareologists.phr/device_capability"
  private let backupScopeChannelName = "tech.softwareologists.phr/backup_scope"
  private let pdfPickerChannelName = "tech.softwareologists.phr/pdf_picker"
  private let secureStorageChannelName = "tech.softwareologists.phr/secure_storage"
  private let biometricAuthChannelName = "tech.softwareologists.phr/biometric_auth"
  private let healthKitChannelName = "tech.softwareologists.phr/health_kit"
  private let localLlmChannelName = "tech.softwareologists.phr/local_llm"
  private let modelDownloadChannelName = "tech.softwareologists.phr/model_download"
  private let backgroundProcessingChannelName = "tech.softwareologists.phr/background_processing"
  private let keychainServiceName = "tech.softwareologists.phr.secure_storage"
  private lazy var healthStore = HKHealthStore()
  private let localLlm = LocalLlmBridge()
  private let modelDownload = ModelDownloadBridge()
  private var pendingPdfPickerResult: FlutterResult?
  private var importBackgroundTask: UIBackgroundTaskIdentifier = .invalid

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    let capabilityChannel = FlutterMethodChannel(
      name: deviceCapabilityChannelName,
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    capabilityChannel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(FlutterMethodNotImplemented)
        return
      }
      if call.method == "getDeviceCapabilities" {
        result(self.readDeviceCapabilities())
      } else {
        result(FlutterMethodNotImplemented)
      }
    }

    let pdfPickerChannel = FlutterMethodChannel(
      name: pdfPickerChannelName,
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    pdfPickerChannel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(FlutterMethodNotImplemented)
        return
      }
      if call.method == "pickPdf" {
        self.presentPdfPicker(result: result)
      } else {
        result(FlutterMethodNotImplemented)
      }
    }

    let secureStorageChannel = FlutterMethodChannel(
      name: secureStorageChannelName,
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    secureStorageChannel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(FlutterMethodNotImplemented)
        return
      }
      self.handleSecureStorageCall(method: call.method, arguments: call.arguments, result: result)
    }

    let biometricChannel = FlutterMethodChannel(
      name: biometricAuthChannelName,
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    biometricChannel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(FlutterMethodNotImplemented)
        return
      }
      switch call.method {
      case "isAvailable":
        let context = LAContext()
        var authError: NSError?
        result(context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &authError))
      case "authenticate":
        let args = call.arguments as? [String: Any]
        let reason = (args?["reason"] as? String) ?? "Unlock WellStrand"
        self.authenticateWithBiometrics(reason: reason, result: result)
      default:
        result(FlutterMethodNotImplemented)
      }
    }

    let healthKitChannel = FlutterMethodChannel(
      name: healthKitChannelName,
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    healthKitChannel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(FlutterMethodNotImplemented)
        return
      }
      self.handleHealthKitCall(method: call.method, arguments: call.arguments, result: result)
    }

    let localLlmChannel = FlutterMethodChannel(
      name: localLlmChannelName,
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    localLlmChannel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(FlutterMethodNotImplemented)
        return
      }
      self.localLlm.handle(call, result: result)
    }

    let modelDownloadChannel = FlutterMethodChannel(
      name: modelDownloadChannelName,
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    modelDownloadChannel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(FlutterMethodNotImplemented)
        return
      }
      self.modelDownload.handle(call, result: result)
    }
    FlutterEventChannel(
      name: modelDownloadChannelName + "/events",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    ).setStreamHandler(modelDownload)

    let backgroundProcessingChannel = FlutterMethodChannel(
      name: backgroundProcessingChannelName,
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    backgroundProcessingChannel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(FlutterMethodNotImplemented)
        return
      }
      self.handleBackgroundProcessingCall(method: call.method, arguments: call.arguments, result: result)
    }

    let backupScopeChannel = FlutterMethodChannel(
      name: backupScopeChannelName,
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    backupScopeChannel.setMethodCallHandler { call, result in
      switch call.method {
      case "excludeFromBackup":
        let args = call.arguments as? [String: Any]
        let paths = args?["paths"] as? [String] ?? []
        for path in paths where FileManager.default.fileExists(atPath: path) {
          var url = URL(fileURLWithPath: path)
          var values = URLResourceValues()
          values.isExcludedFromBackup = true
          try? url.setResourceValues(values)
        }
        result(nil)
      case "openBackupSettings":
        result(false)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  override func application(
    _ application: UIApplication,
    handleEventsForBackgroundURLSession identifier: String,
    completionHandler: @escaping () -> Void
  ) {
    guard identifier == ModelDownloadBridge.sessionIdentifier else {
      completionHandler()
      return
    }
    modelDownload.attachSession(completionHandler: completionHandler)
  }

  func applicationDidReceiveMemoryWarning(_ application: UIApplication) {
    localLlm.unloadForMemoryWarning()
  }

  private func handleSecureStorageCall(
    method: String,
    arguments: Any?,
    result: FlutterResult
  ) {
    guard let args = arguments as? [String: Any],
          let key = args["key"] as? String,
          !key.isEmpty else {
      result(FlutterError(code: "INVALID_ARGUMENTS", message: "Storage key is required.", details: nil))
      return
    }

    switch method {
    case "read":
      var query = baseKeychainQuery(for: key)
      query[kSecReturnData as String] = kCFBooleanTrue
      query[kSecMatchLimit as String] = kSecMatchLimitOne
      var item: CFTypeRef?
      let status = SecItemCopyMatching(query as CFDictionary, &item)
      if status == errSecItemNotFound {
        result(nil)
      } else if status == errSecSuccess, let data = item as? Data, let value = String(data: data, encoding: .utf8) {
        result(value)
      } else {
        result(FlutterError(code: "KEYCHAIN_ERROR", message: "Keychain read failed (\(status)).", details: nil))
      }
    case "write":
      guard let value = args["value"] as? String,
            let data = value.data(using: .utf8) else {
        result(FlutterError(code: "INVALID_ARGUMENTS", message: "Storage value is required.", details: nil))
        return
      }
      let query = baseKeychainQuery(for: key)
      SecItemDelete(query as CFDictionary)
      var addQuery = query
      addQuery[kSecValueData as String] = data
      addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
      let status = SecItemAdd(addQuery as CFDictionary, nil)
      if status == errSecSuccess {
        result(nil)
      } else {
        result(FlutterError(code: "KEYCHAIN_ERROR", message: "Keychain write failed (\(status)).", details: nil))
      }
    case "delete":
      let status = SecItemDelete(baseKeychainQuery(for: key) as CFDictionary)
      if status == errSecSuccess || status == errSecItemNotFound {
        result(nil)
      } else {
        result(FlutterError(code: "KEYCHAIN_ERROR", message: "Keychain delete failed (\(status)).", details: nil))
      }
    case "containsKey":
      var query = baseKeychainQuery(for: key)
      query[kSecMatchLimit as String] = kSecMatchLimitOne
      let status = SecItemCopyMatching(query as CFDictionary, nil)
      if status == errSecSuccess {
        result(true)
      } else if status == errSecItemNotFound {
        result(false)
      } else {
        result(FlutterError(code: "KEYCHAIN_ERROR", message: "Keychain query failed (\(status)).", details: nil))
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func baseKeychainQuery(for key: String) -> [String: Any] {
    return [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: keychainServiceName,
      kSecAttrAccount as String: key,
    ]
  }

  private func authenticateWithBiometrics(reason: String, result: @escaping FlutterResult) {
    let context = LAContext()
    var authError: NSError?
    guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &authError) else {
      result("notAvailable")
      return
    }
    context.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, localizedReason: reason) { success, error in
      DispatchQueue.main.async {
        if success {
          result("authenticated")
          return
        }
        guard let laError = error as? LAError else {
          result("failed")
          return
        }
        switch laError.code {
        case .userCancel, .systemCancel, .userFallback, .appCancel:
          result("cancelled")
        case .biometryLockout:
          result("lockedOut")
        case .biometryNotAvailable, .biometryNotEnrolled:
          result("notAvailable")
        default:
          result("failed")
        }
      }
    }
  }

  private func presentPdfPicker(result: @escaping FlutterResult) {
    guard pendingPdfPickerResult == nil else {
      result(FlutterError(code: "PICKER_BUSY", message: "A PDF picker request is already active.", details: nil))
      return
    }
    guard let presenter = activeRootViewController() else {
      result(FlutterError(code: "NO_VIEW_CONTROLLER", message: "Unable to find active view controller.", details: nil))
      return
    }
    pendingPdfPickerResult = result
    let picker = UIDocumentPickerViewController(forOpeningContentTypes: [UTType.pdf], asCopy: true)
    picker.delegate = self
    picker.allowsMultipleSelection = false
    picker.presentationController?.delegate = self
    presenter.present(picker, animated: true)
  }

  private func activeRootViewController() -> UIViewController? {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    let activeScene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
    let window = activeScene?.windows.first { $0.isKeyWindow } ?? activeScene?.windows.first
    var top = window?.rootViewController
    while let presented = top?.presentedViewController {
      top = presented
    }
    return top
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    let callback = pendingPdfPickerResult
    pendingPdfPickerResult = nil
    guard let callback = callback else { return }
    guard let url = urls.first else {
      callback(nil)
      return
    }
    do {
      let data = try Data(contentsOf: url)
      let fileName = url.lastPathComponent.isEmpty ? "report.pdf" : url.lastPathComponent
      callback([
        "fileName": fileName,
        "bytes": FlutterStandardTypedData(bytes: data),
      ])
    } catch {
      callback(FlutterError(code: "PDF_PICK_ERROR", message: error.localizedDescription, details: nil))
    }
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    let callback = pendingPdfPickerResult
    pendingPdfPickerResult = nil
    callback?(nil)
  }

  func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
    let callback = pendingPdfPickerResult
    pendingPdfPickerResult = nil
    callback?(nil)
  }

  private func readDeviceCapabilities() -> [String: Any] {
    let bytesPerMiB: UInt64 = 1024 * 1024
    let totalRamMb = Int(ProcessInfo.processInfo.physicalMemory / bytesPerMiB)
    let availableRamMb = Int(UInt64(os_proc_available_memory()) / bytesPerMiB)
    let freeStorageMb = readFreeStorageMb(bytesPerMiB: Int64(bytesPerMiB))
    let socModel = readMachineIdentifier()

    return [
      "totalRamMb": totalRamMb,
      "availableRamMb": availableRamMb,
      "freeStorageMb": freeStorageMb,
      "isLowRamDevice": totalRamMb <= 3072,
      "socModel": socModel,
      "cpuCores": ProcessInfo.processInfo.processorCount,
      "platform": "ios",
    ]
  }

  private func readFreeStorageMb(bytesPerMiB: Int64) -> Int {
    let homeUrl = URL(fileURLWithPath: NSHomeDirectory())
    let values = try? homeUrl.resourceValues(forKeys: [
      .volumeAvailableCapacityForImportantUsageKey,
      .volumeAvailableCapacityKey,
    ])
    if let importantBytes = values?.volumeAvailableCapacityForImportantUsage {
      return Int(importantBytes / bytesPerMiB)
    }
    if let availableBytes = values?.volumeAvailableCapacity {
      return Int(Int64(availableBytes) / bytesPerMiB)
    }
    return 0
  }

  private func readMachineIdentifier() -> String {
    var systemInfo = utsname()
    uname(&systemInfo)
    let mirror = Mirror(reflecting: systemInfo.machine)
    return mirror.children.reduce(into: "") { identifier, element in
      guard let value = element.value as? Int8, value != 0 else { return }
      identifier.append(String(UnicodeScalar(UInt8(value))))
    }
  }

  private func handleHealthKitCall(
    method: String,
    arguments: Any?,
    result: @escaping FlutterResult
  ) {
    switch method {
    case "checkAvailability":
      result(HKHealthStore.isHealthDataAvailable() ? "available" : "unsupported")
    case "grantedPermissions":
      guard HKHealthStore.isHealthDataAvailable() else {
        result(["read": [String](), "write": [String]()])
        return
      }
      let args = arguments as? [String: Any]
      let readKeys = args?["read"] as? [String] ?? []
      let writeKeys = args?["write"] as? [String] ?? []
      let grantedWrite = writeKeys.filter { key in
        let types = sampleTypesForWrite(key: key)
        return !types.isEmpty && types.allSatisfy {
          healthStore.authorizationStatus(for: $0) == .sharingAuthorized
        }
      }
      readAuthorizationReadiness(keys: readKeys) { eligibleRead, error in
        if let error = error {
          result(FlutterError(code: "HEALTHKIT_AUTH_ERROR", message: error.localizedDescription, details: nil))
          return
        }
        result(["read": eligibleRead, "write": grantedWrite])
      }
    case "requestPermissions":
      guard HKHealthStore.isHealthDataAvailable() else {
        result(FlutterError(code: "UNAVAILABLE", message: "Apple Health is unavailable on this device.", details: nil))
        return
      }
      let args = arguments as? [String: Any]
      let readKeys = args?["read"] as? [String] ?? []
      let writeKeys = args?["write"] as? [String] ?? []
      var readTypes = Set<HKObjectType>()
      for key in readKeys {
        for type in sampleTypesForRead(key: key) {
          readTypes.insert(type)
        }
      }
      var writeTypes = Set<HKSampleType>()
      for key in writeKeys {
        for type in sampleTypesForWrite(key: key) {
          writeTypes.insert(type)
        }
      }
      healthStore.requestAuthorization(toShare: writeTypes, read: readTypes) { success, error in
        DispatchQueue.main.async {
          if let error = error {
            result(FlutterError(code: "PERMISSION_DENIED", message: error.localizedDescription, details: nil))
            return
          }
          if !success {
            result(["read": [String](), "write": [String]()])
            return
          }
          let grantedWrite = writeKeys.filter { key in
            let types = self.sampleTypesForWrite(key: key)
            return !types.isEmpty && types.allSatisfy {
              self.healthStore.authorizationStatus(for: $0) == .sharingAuthorized
            }
          }
          let eligibleRead = readKeys.filter { !self.sampleTypesForRead(key: $0).isEmpty }
          result(["read": eligibleRead, "write": grantedWrite])
        }
      }
    case "read":
      readHealthKitSamples(arguments: arguments, result: result)
    case "write":
      writeHealthKitSamples(arguments: arguments, result: result)
    case "delete":
      deleteHealthKitSamples(arguments: arguments, result: result)
    case "readClinical":
      result(["observations": [[String: Any]](), "nextCheckpoint": NSNull()])
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func readAuthorizationReadiness(
    keys: [String],
    completion: @escaping ([String], Error?) -> Void
  ) {
    let group = DispatchGroup()
    var eligibleKeys = [String]()
    var queryError: Error?
    for key in Set(keys) {
      let types = Set<HKObjectType>(sampleTypesForRead(key: key))
      guard !types.isEmpty else { continue }
      group.enter()
      healthStore.getRequestStatusForAuthorization(toShare: [], read: types) { status, error in
        DispatchQueue.main.async {
          if let error = error {
            queryError = error
          }
          // HealthKit hides read grants; .unnecessary only means the user has
          // already been asked. Denied reads remain indistinguishable from no data.
          if status == .unnecessary && error == nil {
            eligibleKeys.append(key)
          }
          group.leave()
        }
      }
    }
    group.notify(queue: .main) {
      completion(eligibleKeys, queryError)
    }
  }

  private func sampleTypesForRead(key: String) -> [HKSampleType] {
    switch key {
    case "HeartRate":
      return [HKQuantityType.quantityType(forIdentifier: .heartRate)].compactMap { $0 }
    case "BloodPressure":
      return [
        HKQuantityType.quantityType(forIdentifier: .bloodPressureSystolic),
        HKQuantityType.quantityType(forIdentifier: .bloodPressureDiastolic),
      ].compactMap { $0 }
    case "Weight":
      return [HKQuantityType.quantityType(forIdentifier: .bodyMass)].compactMap { $0 }
    case "Steps":
      return [HKQuantityType.quantityType(forIdentifier: .stepCount)].compactMap { $0 }
    case "BloodGlucose":
      return [HKQuantityType.quantityType(forIdentifier: .bloodGlucose)].compactMap { $0 }
    case "OxygenSaturation":
      return [HKQuantityType.quantityType(forIdentifier: .oxygenSaturation)].compactMap { $0 }
    case "RespiratoryRate":
      return [HKQuantityType.quantityType(forIdentifier: .respiratoryRate)].compactMap { $0 }
    case "RestingHeartRate":
      return [HKQuantityType.quantityType(forIdentifier: .restingHeartRate)].compactMap { $0 }
    case "HeartRateVariability":
      return [HKQuantityType.quantityType(forIdentifier: .heartRateVariabilitySDNN)].compactMap { $0 }
    case "Sleep":
      return [HKCategoryType.categoryType(forIdentifier: .sleepAnalysis)].compactMap { $0 }
    case "Exercise":
      return [HKQuantityType.quantityType(forIdentifier: .appleExerciseTime)].compactMap { $0 }
    case "Height":
      return [HKQuantityType.quantityType(forIdentifier: .height)].compactMap { $0 }
    case "BodyFat":
      return [HKQuantityType.quantityType(forIdentifier: .bodyFatPercentage)].compactMap { $0 }
    case "Menstruation":
      return [HKCategoryType.categoryType(forIdentifier: .menstrualFlow)].compactMap { $0 }
    default:
      return []
    }
  }

  private func sampleTypesForWrite(key: String) -> [HKSampleType] {
    switch key {
    case "BloodPressure", "Weight", "BloodGlucose", "OxygenSaturation", "RespiratoryRate":
      return sampleTypesForRead(key: key)
    default:
      return []
    }
  }

  private func readHealthKitSamples(arguments: Any?, result: @escaping FlutterResult) {
    guard HKHealthStore.isHealthDataAvailable() else {
      result(FlutterError(code: "UNAVAILABLE", message: "Apple Health is unavailable on this device.", details: nil))
      return
    }
    guard let args = arguments as? [String: Any],
          let platformKey = args["platformKey"] as? String else {
      result(FlutterError(code: "INVALID_ARGUMENTS", message: "platformKey is required.", details: nil))
      return
    }
    let types = sampleTypesForRead(key: platformKey)
    guard !types.isEmpty else {
      result(["records": [[String: Any]](), "deletedPlatformRecordIds": [String](), "hasMore": false])
      return
    }

    let formatter = ISO8601DateFormatter()
    let sinceDate = (args["since"] as? String).flatMap { formatter.date(from: $0) } ?? Date.distantPast
    let anchorData = (args["checkpoint"] as? String).flatMap { Data(base64Encoded: $0) }
    let anchor = anchorData.flatMap {
      try? NSKeyedUnarchiver.unarchivedObject(ofClass: HKQueryAnchor.self, from: $0)
    }

    let predicate: NSPredicate? = anchor == nil
      ? HKQuery.predicateForSamples(withStart: sinceDate, end: nil, options: .strictStartDate)
      : nil

    let group = DispatchGroup()
    var collectedRecords = [[String: Any]]()
    var deletedIds = [String]()
    var queryError: Error?
    var latestAnchorData: String?

    for sampleType in types {
      group.enter()
      let query = HKAnchoredObjectQuery(
        type: sampleType,
        predicate: predicate,
        anchor: anchor,
        limit: HKObjectQueryNoLimit
      ) { _, addedObjects, deletedObjects, newAnchor, error in
        defer { group.leave() }
        if let error = error {
          queryError = error
          return
        }
        if let samples = addedObjects as? [HKQuantitySample] {
          for sample in samples {
            if let mapped = self.mapQuantitySample(sample, formatter: formatter) {
              collectedRecords.append(mapped)
            }
          }
        }
        if let samples = addedObjects as? [HKCategorySample] {
          for sample in samples {
            if let mapped = self.mapCategorySample(sample, formatter: formatter) {
              collectedRecords.append(mapped)
            }
          }
        }
        if let deleted = deletedObjects {
          deletedIds.append(contentsOf: deleted.map { $0.uuid.uuidString })
        }
        if let newAnchor = newAnchor,
           let encoded = try? NSKeyedArchiver.archivedData(withRootObject: newAnchor, requiringSecureCoding: true) {
          latestAnchorData = encoded.base64EncodedString()
        }
      }
      healthStore.execute(query)
    }

    group.notify(queue: .main) {
      if let error = queryError {
        result(FlutterError(code: "HEALTHKIT_READ_ERROR", message: error.localizedDescription, details: nil))
        return
      }
      var payload: [String: Any] = [
        "records": collectedRecords,
        "deletedPlatformRecordIds": deletedIds,
        "hasMore": false,
      ]
      if let nextCheckpoint = latestAnchorData {
        payload["nextCheckpoint"] = nextCheckpoint
      }
      result(payload)
    }
  }

  private func mapQuantitySample(
    _ sample: HKQuantitySample,
    formatter: ISO8601DateFormatter
  ) -> [String: Any]? {
    let typeId: String
    let unit: HKUnit
    let unitString: String
    var scale = 1.0

    switch sample.quantityType.identifier {
    case HKQuantityTypeIdentifier.heartRate.rawValue:
      typeId = "heart_rate"
      unit = HKUnit.count().unitDivided(by: .minute())
      unitString = "/min"
    case HKQuantityTypeIdentifier.bloodPressureSystolic.rawValue:
      typeId = "blood_pressure_systolic"
      unit = HKUnit.millimeterOfMercury()
      unitString = "mm[Hg]"
    case HKQuantityTypeIdentifier.bloodPressureDiastolic.rawValue:
      typeId = "blood_pressure_diastolic"
      unit = HKUnit.millimeterOfMercury()
      unitString = "mm[Hg]"
    case HKQuantityTypeIdentifier.bodyMass.rawValue:
      typeId = "body_weight"
      unit = HKUnit.gramUnit(with: .kilo)
      unitString = "kg"
    case HKQuantityTypeIdentifier.stepCount.rawValue:
      typeId = "steps"
      unit = HKUnit.count()
      unitString = "steps"
    case HKQuantityTypeIdentifier.bloodGlucose.rawValue:
      typeId = "blood_glucose"
      unit = HKUnit.gramUnit(with: .milli).unitDivided(by: HKUnit.literUnit(with: .deci))
      unitString = "mg/dL"
    case HKQuantityTypeIdentifier.oxygenSaturation.rawValue:
      typeId = "oxygen_saturation"
      unit = HKUnit.percent()
      unitString = "%"
      scale = 100.0
    case HKQuantityTypeIdentifier.respiratoryRate.rawValue:
      typeId = "respiratory_rate"
      unit = HKUnit.count().unitDivided(by: .minute())
      unitString = "/min"
    case HKQuantityTypeIdentifier.restingHeartRate.rawValue:
      typeId = "resting_heart_rate"
      unit = HKUnit.count().unitDivided(by: .minute())
      unitString = "/min"
    case HKQuantityTypeIdentifier.heartRateVariabilitySDNN.rawValue:
      typeId = "hrv_sdnn"
      unit = HKUnit.secondUnit(with: .milli)
      unitString = "ms"
    case HKQuantityTypeIdentifier.appleExerciseTime.rawValue:
      typeId = "exercise_minutes"
      unit = HKUnit.minute()
      unitString = "min"
    case HKQuantityTypeIdentifier.height.rawValue:
      typeId = "body_height"
      unit = HKUnit.meterUnit(with: .centi)
      unitString = "cm"
    case HKQuantityTypeIdentifier.bodyFatPercentage.rawValue:
      typeId = "body_fat"
      unit = HKUnit.percent()
      unitString = "%"
      scale = 100.0
    default:
      return nil
    }

    var dict: [String: Any] = [
      "typeId": typeId,
      "platformRecordId": sample.uuid.uuidString,
      "time": formatter.string(from: sample.startDate),
      "endTime": formatter.string(from: sample.endDate),
      "value": sample.quantity.doubleValue(for: unit) * scale,
      "unit": unitString,
      "sourceApp": sample.sourceRevision.source.name,
    ]
    if let externalId = sample.metadata?[HKMetadataKeyExternalUUID] as? String {
      dict["clientRecordId"] = externalId
    }
    return dict
  }

  private func isAsleep(_ value: Int) -> Bool {
    if #available(iOS 16.0, *) {
      return [
        HKCategoryValueSleepAnalysis.asleepUnspecified.rawValue,
        HKCategoryValueSleepAnalysis.asleepCore.rawValue,
        HKCategoryValueSleepAnalysis.asleepDeep.rawValue,
        HKCategoryValueSleepAnalysis.asleepREM.rawValue,
      ].contains(value)
    }
    return value == HKCategoryValueSleepAnalysis.asleep.rawValue
  }

  private func mapCategorySample(
    _ sample: HKCategorySample,
    formatter: ISO8601DateFormatter
  ) -> [String: Any]? {
    let typeId: String
    let value: Double
    let unitString: String

    switch sample.categoryType.identifier {
    case HKCategoryTypeIdentifier.sleepAnalysis.rawValue:
      guard isAsleep(sample.value) else { return nil }
      typeId = "sleep_duration"
      value = sample.endDate.timeIntervalSince(sample.startDate) / 60.0
      unitString = "min"
    case HKCategoryTypeIdentifier.menstrualFlow.rawValue:
      guard sample.value != HKCategoryValueMenstrualFlow.none.rawValue else { return nil }
      typeId = "menstrual_period"
      value = 1
      unitString = "1"
    default:
      return nil
    }

    var dict: [String: Any] = [
      "typeId": typeId,
      "platformRecordId": sample.uuid.uuidString,
      "time": formatter.string(from: sample.startDate),
      "endTime": formatter.string(from: sample.endDate),
      "value": value,
      "unit": unitString,
      "sourceApp": sample.sourceRevision.source.name,
    ]
    if let externalId = sample.metadata?[HKMetadataKeyExternalUUID] as? String {
      dict["clientRecordId"] = externalId
    }
    return dict
  }

  private func writeHealthKitSamples(arguments: Any?, result: @escaping FlutterResult) {
    guard HKHealthStore.isHealthDataAvailable() else {
      result(FlutterError(code: "UNAVAILABLE", message: "Apple Health is unavailable on this device.", details: nil))
      return
    }
    guard let args = arguments as? [String: Any],
          let records = args["records"] as? [[String: Any]] else {
      result(FlutterError(code: "INVALID_ARGUMENTS", message: "records list is required.", details: nil))
      return
    }

    let formatter = ISO8601DateFormatter()
    var samples = [HKQuantitySample]()
    var writtenIds = [String]()

    for record in records {
      guard let typeId = record["typeId"] as? String,
            let timeStr = record["time"] as? String,
            let date = formatter.date(from: timeStr),
            let value = (record["value"] as? NSNumber)?.doubleValue else {
        continue
      }
      let endDate = (record["endTime"] as? String).flatMap { formatter.date(from: $0) } ?? date
      guard let (quantityType, quantity) = buildQuantity(typeId: typeId, value: value) else {
        continue
      }
      let clientId = record["clientRecordId"] as? String
      var metadata = [String: Any]()
      if let clientId = clientId {
        metadata[HKMetadataKeyExternalUUID] = clientId
        writtenIds.append(clientId)
      }
      let sample = HKQuantitySample(
        type: quantityType,
        quantity: quantity,
        start: date,
        end: endDate,
        metadata: metadata.isEmpty ? nil : metadata
      )
      samples.append(sample)
    }

    guard !samples.isEmpty else {
      result(["writtenClientRecordIds": [String]()])
      return
    }

    healthStore.save(samples) { success, error in
      DispatchQueue.main.async {
        if let error = error {
          result(FlutterError(code: "HEALTHKIT_WRITE_ERROR", message: error.localizedDescription, details: nil))
          return
        }
        result(["writtenClientRecordIds": success ? writtenIds : [String]()])
      }
    }
  }

  /// Deletes the samples the app wrote for the given records, matched by the external UUID metadata
  /// the write stored. Answers the client ids of every type whose deletion succeeded or found
  /// nothing left to delete.
  private func deleteHealthKitSamples(arguments: Any?, result: @escaping FlutterResult) {
    guard HKHealthStore.isHealthDataAvailable() else {
      result(FlutterError(code: "UNAVAILABLE", message: "Apple Health is unavailable on this device.", details: nil))
      return
    }
    guard let args = arguments as? [String: Any],
          let records = args["records"] as? [[String: Any]] else {
      result(FlutterError(code: "INVALID_ARGUMENTS", message: "records list is required.", details: nil))
      return
    }

    var idsByType = [HKQuantityType: [String]]()
    for record in records {
      guard let typeId = record["typeId"] as? String,
            let value = (record["value"] as? NSNumber)?.doubleValue,
            let clientId = record["clientRecordId"] as? String,
            let (quantityType, _) = buildQuantity(typeId: typeId, value: value) else {
        continue
      }
      idsByType[quantityType, default: []].append(clientId)
    }

    let group = DispatchGroup()
    let lock = NSLock()
    var deletedIds = [String]()
    var lastError: Error?
    for (quantityType, ids) in idsByType {
      group.enter()
      let predicate = HKQuery.predicateForObjects(withMetadataKey: HKMetadataKeyExternalUUID, allowedValues: ids)
      healthStore.deleteObjects(of: quantityType, predicate: predicate) { success, _, error in
        lock.lock()
        if success || (error as? HKError)?.code == .errorNoData {
          deletedIds.append(contentsOf: ids)
        } else {
          lastError = error
        }
        lock.unlock()
        group.leave()
      }
    }
    group.notify(queue: .main) {
      if deletedIds.isEmpty, let error = lastError {
        result(FlutterError(code: "HEALTHKIT_DELETE_ERROR", message: error.localizedDescription, details: nil))
        return
      }
      result(["deletedClientRecordIds": deletedIds])
    }
  }

  private func buildQuantity(typeId: String, value: Double) -> (HKQuantityType, HKQuantity)? {
    switch typeId {
    case "blood_pressure_systolic":
      guard let type = HKQuantityType.quantityType(forIdentifier: .bloodPressureSystolic) else { return nil }
      return (type, HKQuantity(unit: HKUnit.millimeterOfMercury(), doubleValue: value))
    case "blood_pressure_diastolic":
      guard let type = HKQuantityType.quantityType(forIdentifier: .bloodPressureDiastolic) else { return nil }
      return (type, HKQuantity(unit: HKUnit.millimeterOfMercury(), doubleValue: value))
    case "body_weight":
      guard let type = HKQuantityType.quantityType(forIdentifier: .bodyMass) else { return nil }
      return (type, HKQuantity(unit: HKUnit.gramUnit(with: .kilo), doubleValue: value))
    case "blood_glucose":
      guard let type = HKQuantityType.quantityType(forIdentifier: .bloodGlucose) else { return nil }
      let unit = HKUnit.gramUnit(with: .milli).unitDivided(by: HKUnit.literUnit(with: .deci))
      return (type, HKQuantity(unit: unit, doubleValue: value))
    case "oxygen_saturation":
      guard let type = HKQuantityType.quantityType(forIdentifier: .oxygenSaturation) else { return nil }
      return (type, HKQuantity(unit: HKUnit.percent(), doubleValue: value / 100.0))
    case "respiratory_rate":
      guard let type = HKQuantityType.quantityType(forIdentifier: .respiratoryRate) else { return nil }
      return (type, HKQuantity(unit: HKUnit.count().unitDivided(by: .minute()), doubleValue: value))
    default:
      return nil
    }
  }

  private func handleBackgroundProcessingCall(
    method: String,
    arguments: Any?,
    result: @escaping FlutterResult
  ) {
    switch method {
    case "requestNotificationPermission":
      let center = UNUserNotificationCenter.current()
      let categories: Set<UNNotificationCategory> = [
        UNNotificationCategory(identifier: "model_download", actions: [], intentIdentifiers: [], options: []),
        UNNotificationCategory(identifier: "report_processing", actions: [], intentIdentifiers: [], options: []),
        UNNotificationCategory(identifier: "report_ready", actions: [], intentIdentifiers: [], options: []),
      ]
      center.setNotificationCategories(categories)
      center.requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
        DispatchQueue.main.async {
          result(granted)
        }
      }
    case "startImportForeground":
      if importBackgroundTask == .invalid {
        importBackgroundTask = UIApplication.shared.beginBackgroundTask(
          withName: "LabReportAiRefinement"
        ) { [weak self] in
          self?.endImportBackgroundTask()
        }
      }
      result(nil)
    case "updateImportProgress":
      result(nil)
    case "stopImportForeground":
      endImportBackgroundTask()
      result(nil)
    case "showImportReadyNotification":
      let args = arguments as? [String: Any]
      let title = (args?["title"] as? String) ?? "Lab report ready to review"
      let body = (args?["body"] as? String) ?? "Tap to review and save your results."
      let content = UNMutableNotificationContent()
      content.title = title
      content.body = body
      content.categoryIdentifier = "report_ready"
      content.sound = .default
      let request = UNNotificationRequest(
        identifier: "report_ready_import",
        content: content,
        trigger: nil
      )
      UNUserNotificationCenter.current().add(request) { _ in }
      result(nil)
    case "cancelImportNotifications":
      endImportBackgroundTask()
      let center = UNUserNotificationCenter.current()
      center.removePendingNotificationRequests(withIdentifiers: ["report_ready_import"])
      center.removeDeliveredNotifications(withIdentifiers: ["report_ready_import"])
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func endImportBackgroundTask() {
    if importBackgroundTask != .invalid {
      UIApplication.shared.endBackgroundTask(importBackgroundTask)
      importBackgroundTask = .invalid
    }
  }
}
