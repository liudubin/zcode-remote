import UIKit

final class SettingsVC: UIViewController, UITextFieldDelegate {
    private let channelSeg = UISegmentedControl(items: ["z.ai", "bigmodel"])
    private let keyField = UITextField()
    private let saveBtn = UIButton(type: .system)
    private let note = UILabel()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.bg
        title = "设置"
        navigationItem.leftBarButtonItem = UIBarButtonItem(
            title: "完成", style: .done, target: self, action: #selector(close))

        let titleLabel = UILabel()
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.text = "API Key"
        titleLabel.font = UIFont.boldSystemFont(ofSize: 20)
        titleLabel.textColor = Theme.text
        view.addSubview(titleLabel)

        channelSeg.translatesAutoresizingMaskIntoConstraints = false
        channelSeg.selectedSegmentTintColor = Theme.accent
        channelSeg.setTitleTextAttributes([.foregroundColor: UIColor(white: 0.06, alpha: 1)], for: .selected)
        channelSeg.setTitleTextAttributes([.foregroundColor: Theme.dim], for: .normal)
        view.addSubview(channelSeg)

        keyField.translatesAutoresizingMaskIntoConstraints = false
        keyField.backgroundColor = Theme.input
        keyField.textColor = Theme.text
        keyField.font = UIFont.monospacedSystemFont(ofSize: 13, weight: .regular)
        keyField.placeholder = "粘贴 API key（id.secret 格式）"
        keyField.attributedPlaceholder = NSAttributedString(
            string: "粘贴 API key（id.secret 格式）", attributes: [.foregroundColor: Theme.dim])
        keyField.layer.cornerRadius = 12
        keyField.delegate = self
        let pad = UIView(frame: CGRect(x: 0, y: 0, width: 12, height: 1))
        keyField.leftView = pad
        keyField.leftViewMode = .always
        keyField.autocorrectionType = .no
        keyField.autocapitalizationType = .none
        view.addSubview(keyField)

        saveBtn.translatesAutoresizingMaskIntoConstraints = false
        saveBtn.setTitle("保存配置", for: .normal)
        saveBtn.titleLabel?.font = UIFont.boldSystemFont(ofSize: 16)
        saveBtn.setTitleColor(UIColor(white: 0.06, alpha: 1), for: .normal)
        saveBtn.backgroundColor = Theme.accent
        saveBtn.layer.cornerRadius = 14
        saveBtn.addTarget(self, action: #selector(save), for: .touchUpInside)
        view.addSubview(saveBtn)

        note.translatesAutoresizingMaskIntoConstraints = false
        note.numberOfLines = 0
        note.font = UIFont.systemFont(ofSize: 12)
        note.textColor = Theme.dim
        note.text = """
        key 获取：
        · z.ai → z.ai/manage-apikey（开放平台）
        · bigmodel → open.bigmodel.cn 控制台 API Keys
        两种 key 都可跨通道使用；保存后立即生效，无需重启 App。
        """
        view.addSubview(note)

        NSLayoutConstraint.activate([
            titleLabel.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 20),
            titleLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),
            channelSeg.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 14),
            channelSeg.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),
            channelSeg.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20),

            keyField.topAnchor.constraint(equalTo: channelSeg.bottomAnchor, constant: 14),
            keyField.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),
            keyField.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20),
            keyField.heightAnchor.constraint(equalToConstant: 44),

            saveBtn.topAnchor.constraint(equalTo: keyField.bottomAnchor, constant: 18),
            saveBtn.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),
            saveBtn.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20),
            saveBtn.heightAnchor.constraint(equalToConstant: 48),

            note.topAnchor.constraint(equalTo: saveBtn.bottomAnchor, constant: 18),
            note.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),
            note.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20),
        ])

        if let saved = UserDefaults.standard.string(forKey: "zc.key") {
            keyField.text = saved
        }
        let ch = UserDefaults.standard.string(forKey: "zc.channel") ?? "zai"
        channelSeg.selectedSegmentIndex = ch == "bigmodel" ? 1 : 0
    }

    @objc private func close() { dismiss(animated: true) }

    @objc private func save() {
        let key = (keyField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard key.count >= 20 else {
            alert("key 看起来不对", "至少要 20 个字符")
            return
        }
        let channel = channelSeg.selectedSegmentIndex == 1 ? "bigmodel" : "zai"
        do {
            try Engine.shared.writeConfig(key: key, channel: channel)
            UserDefaults.standard.set(key, forKey: "zc.key")
            UserDefaults.standard.set(channel, forKey: "zc.channel")
            alert("已保存", "通道 \(channel) · glm-4.7")
        } catch {
            alert("保存失败", error.localizedDescription)
        }
    }

    private func alert(_ t: String, _ m: String) {
        let a = UIAlertController(title: t, message: m, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "好", style: .default))
        present(a, animated: true)
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        textField.resignFirstResponder()
        return true
    }
}
